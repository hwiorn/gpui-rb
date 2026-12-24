# frozen_string_literal: true

module GPUI
  TextLine = Data.define(:length, :width, :ascent, :descent, :font_size, :wrap_boundaries, :runs)

  TextMetrics = Data.define(:bounds, :line_height, :length, :text, :wrapped_text, :lines, :positions, :line_indices, :hits) do
    def position_for_index(index)
      query("position", checked_index(index))
    end

    def line_layout_for_index(index)
      line = query("line", checked_index(index))
      TextLine.new(**line) if line
    end

    def index_for_position(x, y)
      unless [x, y].all? { |v| (v.is_a?(Integer) || v.is_a?(Float)) && v.abs <= 16_777_216 }
        raise ArgumentError, "invalid window coordinates"
      end

      query("hit", x, y)
    end

    def line_layouts
      query("lines").map { |line| TextLine.new(**line) }.freeze
    end

    private

    def checked_index(index)
      if index.is_a?(Integer) && index.between?(0, text.bytesize)
        return index if index.zero? || index == text.bytesize

        offset = 0
        text.each_grapheme_cluster do |cluster|
          offset += cluster.bytesize
          return index if offset == index
          break if offset > index
        end
      end
      raise ArgumentError, "expected a grapheme-aligned UTF-8 byte index"
    end

    def query(operation, x = 0, y = 0)
      unless Thread.current[:gpui_text_metrics].equal?(self) && GPUI.respond_to?(:native_text_query, true)
        raise RuntimeError, "native queries require the current text layout callback"
      end

      JSON.parse(GPUI.send(:native_text_query, operation, x, y), freeze: true, symbolize_names: true)
    end
  end

  TextLayout = Data.define(:content, :id, :size, :style, :paint, :indices, :points, :highlights, :callback, :rich) do
    def self.key(id)
      raise TypeError, "expected String text id" unless id.is_a?(String)
      raise ArgumentError, "invalid text id" unless id.valid_encoding? && id.bytesize <= 128 && !id.strip.empty?

      id.dup.freeze
    end
  end

  class Builder
    def text_layout(content, id:, size: 14, style: nil, paint: :both, indices: [], points: [], highlights: [], &callback)
      measure_paragraph(content, id, size, style, paint, indices, points, highlights, callback, nil)
    end

    def rich_text_layout(id:, on_layout:, size: 14, style: nil, mode: :highlights, paint: :both, indices: [], points: [], &block)
      paragraph = styled_paragraph(size, style, mode, &block)
      measure_paragraph(paragraph.spans.map(&:content).join, id, size, style, paint, indices, points, [], on_layout, paragraph)
    end

    private

    def measure_paragraph(content, id, size, style, paint, indices, points, highlights, callback, rich)
      raise ArgumentError, "expected layout callback" unless callback.is_a?(Proc)
      raise TypeError, "expected String text" unless content.is_a?(String)
      text = content.encode("UTF-8").freeze
      unless text.valid_encoding? && text.bytesize.between?(1, 262_144) && size.is_a?(Integer) && size.between?(1, 1024)
        raise ArgumentError, "invalid text or font size"
      end
      raise ArgumentError, "invalid paint mode" unless %i[both foreground background none].include?(paint)
      unless [indices, points, highlights].all? { |items| items.is_a?(Array) && items.size <= 256 }
        raise ArgumentError, "expected at most 256 probes per array"
      end
      boundary = lambda do |index|
        index.is_a?(Integer) && index.between?(0, text.bytesize) &&
          (index == text.bytesize || text.getbyte(index) & 0xc0 != 0x80)
      end
      raise ArgumentError, "invalid UTF-8 byte index" unless indices.all?(&boundary)

      coordinates = points.map do |pair|
        unless pair.is_a?(Array) && pair.size == 2 &&
               pair.all? { |v| (v.is_a?(Integer) || v.is_a?(Float)) && v.abs <= 16_777_216 }
          raise ArgumentError, "expected window pixel coordinate pair"
        end
        pair.dup.freeze
      end
      last = 0
      marks = highlights.map do |range|
        unless range.is_a?(Array) && range.size == 3 && boundary.call(range[0]) && boundary.call(range[1]) &&
               last <= range[0] && range[0] < range[1] && range[2].is_a?(String)
          raise ArgumentError, "expected ordered, non-overlapping UTF-8 highlight ranges"
        end
        last = range[1]
        [range[0], range[1], Style.new(background: range[2]).rgb_pixels.fetch(:background)].freeze
      end
      pending = indices.to_h { |index| [index, true] }
      marks.each { |start, finish, _| pending[start] = pending[finish] = true }
      if rich
        boundary_offset = 0
        rich.spans.each { |span| pending[boundary_offset += span.content.bytesize] = true }
      end
      pending.delete(0)
      offset = 0
      text.each_grapheme_cluster do |cluster|
        break if pending.empty?

        offset += cluster.bytesize
        pending.delete(offset)
      end
      raise ArgumentError, "text position splits a grapheme" unless pending.empty?

      append(TextLayout.new(text, TextLayout.key(id), size, Style.new.merge(style), paint,
                            indices.dup.freeze, coordinates.freeze, marks.freeze, callback, rich))
    end
  end

  class Session
    TextRequest = Struct.new(:signature, :token, :last_report)
    private_constant :TextRequest

    def report_text(id, token, wire)
      return if @desktop.closed?

      if @text_callbacks.key?(id)
        callback = @text_callbacks[id]
        request = @text_reports&.[](id)
      else
        view = @lists.find { |frame| frame.text_probes.key?(id) }
        return unless view

        callback, request = view.text_probes.fetch(id)
      end
      return unless callback
      return unless request && request.token == token
      return if request.last_report == wire

      values = JSON.parse(wire, freeze: true, symbolize_names: true)
      request.last_report = wire
      in_window do
        previous = Thread.current[:gpui_text_metrics]
        begin
          metrics = TextMetrics.new(**values)
          Thread.current[:gpui_text_metrics] = metrics
          callback.call(metrics)
        ensure
          Thread.current[:gpui_text_metrics] = previous
        end
      end
      update(nil)
    end

    private

    def register_text(id, callback)
      raise ArgumentError, "duplicate text id" if @text_callbacks.key?(id)

      @text_callbacks[id] = callback
    end

    def text_request(previous, signature)
      return previous if previous && previous.signature == signature

      @text_serial = @text_serial.to_i + 1
      TextRequest.new(signature, @text_serial, nil)
    end

    def encode_text_layout(node)
      # The same native frame may defer several probes. Refreshing one must not
      # invalidate siblings whose layout requests are unchanged.
      attributes = node.to_h.except(:callback)
      signature = [attributes, @viewport, node.callback.source_location]
      if @lazy_visuals
        context = @lazy_visuals
        request = context.view.visual(context.row, :probe, node.id, 0) { |old| text_request(old, signature) }
        context.view.text_probes[node.id] = [node.callback, request]
      else
        register_text(node.id, node.callback)
        @text_reports ||= {}
        request = @text_reports[node.id] = text_request(@text_reports[node.id], signature)
      end
      wire = attributes.except(:rich).merge(kind: :text_layout, style: node.style.pixels, request: request.token)
      if node.rich
        wire.delete(:content)
        wire[:rich] = { mode: node.rich.mode, spans: node.rich.spans.map(&:to_h) }
      end
      wire
    end
  end

  def self.dispatch_text_layout(route, id, token, wire)
    @windows.fetch(route).report_text(id, token, wire)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_text_layout
end
