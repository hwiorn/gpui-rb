# frozen_string_literal: true

module GPUI
  Span = Data.define(:content, :color, :weight, :italic, :font, :background)
  RichText = Data.define(:spans, :size, :style, :mode)

  class Inline
    def initialize
      @spans = []
      @bytes = 0
      @ranges = {}
      @range_ends = {}
    end

    def span(content, color: nil, weight: :normal, italic: false, font: nil, background: nil)
      raise TypeError, "expected String" unless content.is_a?(String)
      raise TypeError, "expected true, false or :oblique italic" unless [true, false, :oblique].include?(italic)
      GPUI.send(:font_weight, weight)
      raise ArgumentError, "too many spans" if @spans.length >= 4096

      text = content.encode(Encoding::UTF_8)
      unless text.valid_encoding? && !text.empty? && @bytes + text.bytesize <= 262_144
        raise ArgumentError, "expected nonempty UTF-8 spans totaling at most 256 KiB"
      end

      appearance = Style.new(color:, font:, background:)
      colors = appearance.rgb_pixels
      @bytes += text.bytesize
      @spans << Span.new(text.freeze, colors[:color], weight, italic, appearance.font, colors[:background])
      nil
    end

    # All ranges use exclusive UTF-8 byte offsets in the assembled paragraph.
    def run(range, color: nil, background: nil, weight: nil, italic: nil, font: nil)
      add_range(:run, range, color:, background:, weight:, italic:, font:)
    end

    def highlight(range, color: nil, background: nil, weight: nil, italic: nil)
      add_range(:highlight, range, color:, background:, weight:, italic:)
    end

    def font_family(range, family)
      raise ArgumentError, "expected font family" unless family.is_a?(String)

      add_range(:font, range, font: family)
    end

    def finish
      raise ArgumentError, "rich_text requires at least one span" if @spans.empty?

      @spans.freeze
      return @spans if @ranges.empty?

      # GPUI applies font overrides only to fully covered runs. Split at every
      # endpoint before sending the ordered runs to the native renderer.
      text = @spans.map(&:content).join
      starts = {}
      offset = 0
      @spans.each do |span|
        starts[offset] = span
        offset += span.content.bytesize
      end
      edges = (starts.keys + @ranges.values.flat_map(&:keys) + [offset]).uniq.sort
      pending = edges.to_h { |edge| [edge, true] }
      offset = 0
      text.each_grapheme_cluster { |cluster| pending.delete(offset += cluster.bytesize) }
      pending.delete(0)
      raise ArgumentError, "range splits a grapheme" unless pending.empty?

      base = nil
      overlays = {}
      edges.each_cons(2).map do |left, right|
        base = starts.fetch(left, base)
        %i[run highlight font].each do |layer|
          changes = @ranges[layer]
          overlays[layer] = changes[left] if changes&.key?(left)
        end
        base.with(content: text.byteslice(left...right).freeze, **overlays.fetch(:run, {}),
                  **overlays.fetch(:highlight, {}), **overlays.fetch(:font, {}))
      end.freeze
    end

    private

    def add_range(layer, range, color: nil, background: nil, font: nil, weight: nil, italic: nil)
      changes = @ranges[layer] ||= {}
      unless range.is_a?(Range) && range.exclude_end? && range.begin.is_a?(Integer) && range.end.is_a?(Integer) &&
             range.begin >= @range_ends.fetch(layer, 0) && range.begin < range.end && range.end <= @bytes
        raise ArgumentError, "expected ordered, non-overlapping exclusive byte ranges"
      end
      GPUI.send(:font_weight, weight) unless weight.nil?
      raise ArgumentError, "invalid italic" unless [nil, true, false, :oblique].include?(italic)

      style = Style.new(color:, background:, font:)
      attrs = style.rgb_pixels.slice(:color, :background).merge(weight:, italic:, font: style.font).compact
      raise ArgumentError, "empty style range" if attrs.empty?

      @range_ends[layer] = range.end
      changes[range.begin] = attrs
      changes[range.end] = {}
      nil
    end
  end

  class Builder
    def rich_text(size: 14, style: nil, mode: :highlights, &block)
      append(styled_paragraph(size, style, mode, &block))
    end

    private

    def styled_paragraph(size, style, mode)
      raise ArgumentError, "invalid rich text mode" unless %i[highlights default runs].include?(mode)
      raise ArgumentError, "rich_text requires a block" unless block_given?
      raise TypeError, "expected Integer size" unless size.is_a?(Integer)
      raise ArgumentError, "size must be 1..1024" unless size.between?(1, 1024)

      inline = Inline.new
      yield inline
      RichText.new(inline.finish, size, Style.new.merge(style), mode)
    end
  end
end
