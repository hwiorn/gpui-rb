# frozen_string_literal: true

module GPUI
  # A payload is resolved by its session token. Only the optional preview crosses into the renderer.
  DragPayload = Data.define(:kind, :data) do
    def self.label(value, limit)
      raise TypeError, "expected a string" unless value.is_a?(String)

      text = String.new(value).force_encoding(Encoding::UTF_8)
      unless text.bytesize.between?(1, limit) && text.valid_encoding? &&
             !text.match?(/\A[[:space:]]*\z|[[:cntrl:]\u2028\u2029]/)
        raise ArgumentError, "invalid single-line UTF-8 label"
      end
      text.freeze
    end

    def initialize(kind:, data:)
      raise TypeError, "expected drag data object" unless data.instance_of?(Hash)

      budget = { nodes: 4096, bytes: 65_536 }
      super(kind: DragPayload.label(kind, 128), data: snapshot(data, 0, budget))
    end

    private

    def snapshot(value, depth, budget)
      budget[:nodes] -= 1
      raise ArgumentError, "drag data too deep or large" if depth > 16 || budget[:nodes].negative?

      case value
      when String
        budget[:bytes] -= value.bytesize
        raise ArgumentError, "drag data too large" if budget[:bytes].negative?

        text = String.new(value).force_encoding(Encoding::UTF_8)
        raise ArgumentError, "invalid drag text" unless text.valid_encoding?

        text.freeze
      when Array
        raise ArgumentError, "drag array too large" if value.size > budget[:nodes]

        value.map { |item| snapshot(item, depth + 1, budget) }.freeze
      when Hash
        result = {}
        value.each do |key, item|
          raise TypeError, "expected string drag keys" unless key.is_a?(String)
          name = snapshot(key, depth + 1, budget)
          raise ArgumentError, "duplicate drag key" if result.key?(name)

          result[name] = snapshot(item, depth + 1, budget)
        end
        result.freeze
      when Integer
        raise ArgumentError, "drag integer exceeds 64 bits" if value.bit_length > 63
        value
      when Float
        raise ArgumentError, "nonfinite drag number" unless value.finite?
        value
      when nil, true, false then value
      else raise TypeError, "unsupported drag data"
      end
    end
  end

  # An identity capability shared by the source and its targets, never encoded.
  class DragChannel
    def initialize(type = BasicObject)
      raise TypeError, "expected a class or module" unless type.is_a?(Module)

      @type = type
      freeze
    end

    def accepts?(value) = @type === value
  end

  class DragPreview
    attr_reader :child, :interactive

    def initialize(gap: 0, style: nil, interactive: false, &block)
      raise TypeError, "expected boolean interactive" unless [true, false].include?(interactive)

      @interactive = interactive
      @child = Builder.layout(:column, gap, Style.new, Style.new.merge(style), &block)
      validate(@child, 0, { nodes: 32, text: 2048, shapes: 128 })
      freeze
    end

    private

    def validate(node, depth, budget)
      budget[:nodes] -= 1
      raise ArgumentError, "drag preview too deep or large" if depth > 6 || budget[:nodes].negative?

      case node
      when Layout
        unless %i[row column].include?(node.kind) && !node.children.empty?
          raise ArgumentError, "expected a nonempty preview row or column"
        end
        node.children.each { |child| validate(child, depth + 1, budget) }
      when Text
        budget[:text] -= node.content.bytesize
        raise ArgumentError, "invalid drag preview text" if node.id || node.accessible || budget[:text].negative?
      when Interactive
        raise ArgumentError, "expected interactive: true" unless @interactive
        validate(node.child, depth + 1, budget)
      when Canvas
        budget[:shapes] -= node.shapes.size
        raise ArgumentError, "drag preview canvas too large" if budget[:shapes].negative? || node.width > 320 || node.height > 160
      else raise ArgumentError, "expected passive drag preview content"
      end
    end
  end

  def self.drag_preview(**options, &block)
    DragPreview.new(**options, &block)
  end

  DragAuxEvent = Data.define(:button, :x, :y, :click_count, :shift, :alt, :control, :platform)

  DragFile = Data.define(:path, :directory) do
    def initialize(path:, directory: false)
      raise TypeError, "expected a path string" unless path.is_a?(String)
      raise TypeError, "expected directory flag" unless [true, false].include?(directory)

      path = path.encode(Encoding::UTF_8)
      absolute = path.start_with?("/") || (File::ALT_SEPARATOR && path.match?(/\A(?:[a-z]:[\\\/]|\\\\)/i))
      unless absolute && path.valid_encoding? && path.bytesize.between?(1, 32_768) && !path.include?("\0")
        raise ArgumentError, "expected an absolute UTF-8 path"
      end
      super(path: path.freeze, directory:)
    end
  end

  DragMoveEvent = Data.define(:drag, :x, :y, :width, :height) do
    alias dragged_item drag

    def inside? = x >= 0 && x < width && y >= 0 && y < height
  end

  module DragFiles
    def self.snapshot(files)
      unless files.is_a?(Array) && files.size.between?(1, 1024) && files.all? { |file| file.is_a?(DragFile) }
        raise ArgumentError, "expected 1..1024 drag files"
      end
      files.dup.freeze
    end
  end
  private_constant :DragFiles

  Auxiliary = Data.define(:child, :disabled, :on_aux_click, :on_aux_event)
  Draggable = Data.define(:payload, :child, :external_drag_payload, :on_aux_click, :preview, :on_aux_event, :channel)
  DropTarget = Data.define(:on_drop, :child, :can_drop, :on_drag_move, :on_aux_click, :drag_over, :group, :group_drag_over,
                           :payload_kind, :on_aux_event, :channel)

  class Builder
    def auxiliary(on_aux_click: nil, on_aux_event: nil, disabled: false, style: nil, &block)
      raise TypeError, "expected boolean disabled" unless [true, false].include?(disabled)
      handlers = [on_aux_click, on_aux_event].compact
      raise ArgumentError, "expected an auxiliary click handler" if handlers.empty?
      raise TypeError, "expected auxiliary click handlers" unless handlers.all?(Proc)

      child = Builder.layout(:column, 0, @button_style, Style.new.merge(style), &block)
      validate_face(child)
      append(Auxiliary.new(child, disabled, on_aux_click, on_aux_event))
    end

    def draggable(payload, channel: nil, style: nil, external_drag_payload: nil, on_aux_click: nil, preview: nil, on_aux_event: nil, &block)
      unless channel.nil?
        raise TypeError, "expected a drag channel" unless channel.instance_of?(DragChannel)
        raise TypeError, "wrong payload type for drag channel" unless channel.accepts?(payload)
        raise ArgumentError, "local drags cannot export files" unless external_drag_payload.nil?
      end
      if channel.nil? && !payload.instance_of?(DragPayload)
        raise TypeError, "expected a String or DragPayload" unless payload.is_a?(String)

        payload = payload.encode(Encoding::UTF_8)
        unless payload.valid_encoding? && payload.bytesize.between?(1, 4096) && !payload.include?("\0")
          raise ArgumentError, "expected 1..4096 bytes of UTF-8 without NUL"
        end
      end
      preview = DragPayload.label(preview, 256) unless preview.nil? || preview.is_a?(DragPreview)
      [on_aux_click, on_aux_event].compact.each do |callback|
        raise TypeError, "expected auxiliary click handler" unless callback.is_a?(Proc)
      end
      unless external_drag_payload.nil? || external_drag_payload.is_a?(Proc)
        external_drag_payload = DragFiles.snapshot(external_drag_payload)
      end
      child = Builder.layout(:column, 0, @button_style, Style.new.merge(style), &block)
      payload.freeze if channel.nil?
      append(Draggable.new(payload, child, external_drag_payload, on_aux_click, preview, on_aux_event, channel))
    end

    def drop_target(on_drop:, channel: nil, style: nil, can_drop: nil, on_drag_move: nil, on_aux_click: nil,
                    drag_over: nil, group: nil, group_drag_over: nil, payload_kind: nil, on_aux_event: nil, &block)
      unless channel.nil?
        raise TypeError, "expected a drag channel" unless channel.instance_of?(DragChannel)
        raise ArgumentError, "choose one drag type" unless payload_kind.nil?
      end
      payload_kind = DragPayload.label(payload_kind, 128) unless payload_kind.nil?
      raise TypeError, "expected a drop callback" unless on_drop.is_a?(Proc)
      [can_drop, on_drag_move, on_aux_click, on_aux_event].compact.each do |callback|
        raise TypeError, "expected a callback" unless callback.is_a?(Proc)
      end
      [drag_over.is_a?(Proc) ? nil : drag_over, group_drag_over].compact.each do |highlight|
        raise TypeError, "expected a style" unless highlight.is_a?(Style)
        raise ArgumentError, "drag highlights cannot nest hover styles" if highlight.hover
      end
      unless group.nil? && group_drag_over.nil?
        unless group_drag_over && group.is_a?(String) && group.valid_encoding? && group.bytesize.between?(1, 128) &&
               !group.strip.empty? && !group.include?("\0")
          raise ArgumentError, "expected a named drag group and its style"
        end
        group = group.encode(Encoding::UTF_8).freeze
      end
      child = Builder.layout(:column, 0, @button_style, Style.new.merge(style), &block)
      append(DropTarget.new(on_drop, child, can_drop, on_drag_move, on_aux_click, drag_over, group, group_drag_over,
                            payload_kind, on_aux_event, channel))
    end
  end

  class Session
    # What a gesture carries, or nil once its window is closed or no longer offers it.
    def dragged(source)
      raise IndexError, "invalid source token" unless source.is_a?(Integer) && source.positive?

      @drag_sources[source] unless @desktop.closed?
    end

    # The source can belong to another window of the application.
    def can_drop?(source, target, from = self)
      return false if @desktop.closed?

      item = from&.dragged(source)
      return false unless item

      handlers = @drop_targets[target]
      return false unless handlers && matches_payload?(handlers, item)
      return true unless handlers[:can_drop]

      result = handlers[:can_drop].call(item.payload)
      raise TypeError, "expected boolean drop decision" unless [true, false].include?(result)

      result
    end

    def drag_highlight(source, target, from = self)
      return if @desktop.closed?

      handlers = @drop_targets[target]
      item = from&.dragged(source)
      return unless item && handlers && matches_payload?(handlers, item)

      style = handlers[:drag_over]
      style = style.call(item.payload) if style.is_a?(Proc)
      return if style.nil?
      raise TypeError, "expected a drag style" unless style.is_a?(Style)
      raise ArgumentError, "drag highlights cannot nest hover styles" if style.hover

      style.pixels
    end

    def drag_visual(source)
      @drag_visuals[source] if !@desktop.closed? && @drag_sources.key?(source)
    end

    def transfer(source, target, from = self)
      return JSON.generate(patch: []) unless can_drop?(source, target, from)

      # The question can close the window the payload comes from.
      item = from.dragged(source)
      return JSON.generate(patch: []) unless item

      in_window { @drop_targets[target].fetch(:on_drop).call(item.payload) }
      update(nil)
    end

    def drag_move(source, target, bounds, from = self)
      return JSON.generate(patch: []) if @desktop.closed?

      handlers = @drop_targets[target]
      callback = handlers&.fetch(:on_drag_move, nil)
      item = from&.dragged(source)
      return JSON.generate(patch: []) unless callback && item && matches_payload?(handlers, item)
      unless bounds.is_a?(Array) && bounds.length == 4 &&
             bounds.all? { |n| (n.is_a?(Integer) || n.is_a?(Float)) && n.to_f.finite? } &&
             bounds[2] >= 0 && bounds[3] >= 0
        raise ArgumentError, "invalid drag bounds"
      end
      in_window { callback.call(DragMoveEvent.new(item.payload, *bounds.map(&:to_f))) }
      update(nil)
    end

    def drag_aux(source, id, button, x = nil, y = nil, count = nil, flags = nil)
      return JSON.generate(patch: []) if @desktop.closed?

      node = source ? @drag_sources[id] : @drop_targets[id]
      return JSON.generate(patch: []) unless node
      raise ArgumentError, "invalid button" unless %w[right middle back forward].include?(button)

      callback = source ? node.on_aux_click : node[:on_aux_click]
      details = source ? node.on_aux_event : node[:on_aux_event]
      return JSON.generate(patch: []) unless callback || details

      if details
        unless [x, y].all? { |n| n.is_a?(Float) && n.finite? } && count.is_a?(Integer) && count >= 0 &&
               flags.is_a?(Integer) && flags.between?(0, 15)
          raise ArgumentError, "invalid auxiliary click"
        end
        event = DragAuxEvent.new(button.to_sym, x, y, count, *4.times.map { |i| flags[i] == 1 })
      end
      in_window do
        callback&.call(button.to_sym)
        details&.call(event)
      end
      update(nil)
    end

    def drag_export(id)
      return if @desktop.closed?

      source = @drag_sources[id]
      return unless source && !source.channel

      files = source.external_drag_payload
      if files.is_a?(Proc)
        result = files.call(source.payload)
        return if result.nil? || @desktop.closed? || !@drag_sources[id].equal?(source)

        files = DragFiles.snapshot(result)
      end
      files&.map { |file| [file.path, file.directory] }
    end

    private

    def matches_payload?(handlers, item)
      return false unless handlers.key?(:on_drop)

      channel = handlers.fetch(:channel)
      return channel.equal?(item.channel) if channel || item.channel

      payload = item.payload
      kind = handlers.fetch(:payload_kind)
      payload.is_a?(DragPayload) ? payload.kind == kind : kind.nil?
    end

    def reset_drag
      @drag_visuals = {}
      @previous_sources = @drag_sources || {}
      @drag_sources = {}
      @next_source ||= 0
    end

    def encode_drag(node)
      old_id, old = @previous_sources.shift
      # Inline resolvers are routinely rebuilt. Keep the gesture token, but consult
      # only the current source when GPUI requests the external payload.
      same = old && old.channel.equal?(node.channel) &&
             ((old.external_drag_payload.is_a?(Proc) && node.external_drag_payload.is_a?(Proc)) ||
              old.external_drag_payload == node.external_drag_payload)
      if same
        same = if node.channel
                 BasicObject.instance_method(:equal?).bind_call(old.payload, node.payload)
               else
                 old.payload.eql?(node.payload)
               end
      end
      id = same ? old_id : (@next_source += 1)
      @drag_sources[id] = node
      preview = node.preview
      if preview.is_a?(DragPreview)
        visual = encode(preview.child)
        if preview.interactive
          @drag_visuals[id] = visual
          preview = { live: visual }
        else
          preview = visual
        end
      end
      { kind: :draggable, id:, external: !node.external_drag_payload.nil?, auxiliary: !node.on_aux_click.nil? || !node.on_aux_event.nil?,
        preview:,
        child: encode(node.child) }.compact
    end

    def encode_auxiliary(node)
      id = @drop_targets.register(node.to_h.slice(:on_aux_click, :on_aux_event)) unless node.disabled
      { kind: :auxiliary, id:, child: encode(node.child) }.compact
    end

    def encode_target(node)
      id = @drop_targets.register(node.to_h.slice(:on_drop, :can_drop, :on_drag_move, :on_aux_click, :on_aux_event, :payload_kind, :channel, :drag_over))
      { kind: :drop_target, id:, track_move: !node.on_drag_move.nil?, auxiliary: !node.on_aux_click.nil? || !node.on_aux_event.nil?,
        dynamic_drag_over: node.drag_over.is_a?(Proc),
        drag_over: node.drag_over.is_a?(Style) ? node.drag_over.pixels : nil, group: node.group, group_drag_over: node.group_drag_over&.pixels,
        child: encode(node.child) }.compact
    end
  end

  def self.dispatch_transfer(source_route, target_route, source, target)
    @windows.fetch(target_route).transfer(source, target, @windows.find(source_route))
  rescue Exception => error # Keep the original exception for GPUI.windows to raise after native teardown.
    @callback_error ||= error
    raise
  end

  def self.dispatch_drag(route, kind, *args)
    window = @windows.fetch(route)
    case kind
    when "highlight", "permit", "move"
      from, source, target, *bounds = args
      from = @windows.find(from)
      case kind
      when "highlight" then JSON.generate(window.drag_highlight(source, target, from))
      when "permit" then window.can_drop?(source, target, from)
      else window.drag_move(source, target, *bounds, from)
      end
    when "visual" then JSON.generate(window.drag_visual(*args))
    when "aux" then window.drag_aux(*args)
    when "export" then JSON.generate(window.drag_export(*args))
    when "exit" then window.file_drop_exit(*args)
    else raise ArgumentError, "unknown drag operation"
    end
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_transfer, :dispatch_drag
end
