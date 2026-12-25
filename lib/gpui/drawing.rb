# frozen_string_literal: true

require_relative "path"
require_relative "svg"

module GPUI
  Canvas = Data.define(:width, :height, :shapes)

  class Drawing
    NESTING = 16
    private_constant :NESTING

    def initialize(width, height)
      @width = dimension(width)
      @height = dimension(height)
      @shapes = []
      @depth = 0
    end

    # Encoded PNG, JPEG, GIF, BMP, WebP, TIFF, ICO or PNM bytes, stretched to the box. The first frame only.
    def image(x, y, width, height, bytes, radius: 0, opacity: 1, grayscale: false)
      raise TypeError, "expected boolean grayscale" unless [true, false].include?(grayscale)

      shape = { kind: :image, x: coordinate(x), y: coordinate(y), width: dimension(width), height: dimension(height),
                data: GPUI.send(:encoded_image, bytes).unpack1("H*").freeze }
      shape[:radius] = radius unless nonnegative(radius).zero?
      shape[:opacity] = opacity unless bounded(opacity, 0..1) == 1
      shape[:grayscale] = true if grayscale
      @shapes << shape.freeze
      nil
    end

    # Cut what the block draws at the edge of a box. Coordinates stay those of the canvas.
    def clip(x, y, width, height)
      raise ArgumentError, "clip requires a block" unless block_given?

      @shapes << { kind: :clip, x: coordinate(x), y: coordinate(y), width: dimension(width), height: dimension(height),
                   shapes: nested { |inner| yield inner } }.freeze
      nil
    end

    # Paint the shapes of the block as one batch above the earlier shapes. Within the batch GPUI paints by kind:
    # shadows, boxes and circles, paths, lines under text, then text, SVG and images.
    def layer
      raise ArgumentError, "layer requires a block" unless block_given?

      @shapes << { kind: :layer, shapes: nested { |inner| yield inner } }.freeze
      nil
    end

    # The border lies inside the box. Its width is one number or [top, right, bottom, left].
    def rect(x, y, width, height, fill: nil, radius: 0, opacity: 1, border_width: nil, border_color: nil, border_style: nil)
      edge = border(border_width, border_color, border_style)
      raise ArgumentError, "a box needs a fill or a border" if fill.nil? && edge.empty?

      shape = { kind: :rect, x: coordinate(x), y: coordinate(y), width: dimension(width), height: dimension(height) }
      shape[:radius] = radius unless nonnegative(radius).zero?
      shape[:opacity] = opacity unless bounded(opacity, 0..1) == 1
      shape[:color] = color_code(fill) unless fill.nil?
      @shapes << shape.merge(edge).freeze
      nil
    end

    # The silhouette of SVG source in one color, fitted into the box without stretching.
    def svg(x, y, width, height, source, color:, rotation: 0, opacity: 1)
      raise TypeError, "expected SVG String" unless source.is_a?(String)

      turn = bounded(rotation, -360..360).zero? ? {} : { rotation: }
      [x, y].each { |value| coordinate(value) }
      checked, ratio = SvgSource.measure(source)
      # GPUI scales by the width alone, so give it a box with the proportions of the source.
      if dimension(width) > dimension(height) * ratio
        fitted = height * ratio
        x += (width - fitted) / 2.0
        width = fitted
      else
        fitted = width / ratio
        y += (height - fitted) / 2.0 unless fitted == height
        height = fitted
      end
      add(:svg, x, y, color, opacity:, width: dimension(width), height: dimension(height), source: checked, **turn)
    end

    # A straight or wavy line to the right of its top-left corner.
    def underline(x, y, width, color:, thickness: 1, wavy: false, opacity: 1)
      raise TypeError, "expected boolean wavy" unless wavy.equal?(true) || wavy.equal?(false)

      add(:underline, x, y, color, opacity:, width: dimension(width), thickness: dimension(thickness), wavy:)
    end

    def gradient(x, y, width, height, from:, to:, angle: 0, start: 0, stop: 1, space: :srgb, radius: 0, opacity: 1, from_opacity: 1, to_opacity: 1)
      add(:gradient, x, y, from, opacity:, width: dimension(width), height: dimension(height), radius: nonnegative(radius),
          **ramp(to, angle, start, stop, space, from_opacity, to_opacity))
    end

    def gradient_polygon(points, from:, to:, angle: 0, start: 0, stop: 1, space: :srgb, opacity: 1, from_opacity: 1, to_opacity: 1,
                         fill_rule: nil)
      add_shape(:gradient_polygon, from, opacity:, points: geometry(points, 3), **ramp(to, angle, start, stop, space, from_opacity, to_opacity),
                                         **fill_shape(fill_rule))
    end

    def pattern(x, y, width, height, color:, stripe: 4, gap: 4, radius: 0, opacity: 1)
      # GPUI packs both distances in a u32 after multiplying by 255.
      add(:pattern, x, y, color, opacity:, width: dimension(width), height: dimension(height), radius: nonnegative(radius),
          stripe: bounded(stripe, 0.01..255), gap: bounded(gap, 0.01..255))
    end

    def shadow(x, y, width, height, color:, dx: 0, dy: 0, blur: 0, spread: 0, radius: 0, opacity: 1, inset: false)
      raise TypeError, "expected boolean inset" unless inset.equal?(true) || inset.equal?(false)

      add(:shadow, x, y, color, width: dimension(width), height: dimension(height), radius: nonnegative(radius),
          dx: coordinate(dx), dy: coordinate(dy), blur: nonnegative(blur), spread: coordinate(spread),
          opacity: bounded(opacity, 0..1), inset:)
    end

    def circle(x, y, radius, fill:, opacity: 1)
      add(:circle, x, y, fill, opacity:, radius: dimension(radius))
    end

    def line(x, y, x2, y2, color:, width: 1, opacity: 1, cap: nil, join: nil, miter_limit: nil)
      add(:line, x, y, color, opacity:, x2: coordinate(x2), y2: coordinate(y2), width: dimension(width), **stroke_shape(cap, join, miter_limit))
    end

    # allium:GPUI/CanvasLabel
    def text(x, y, content, color:, size: 14, opacity: 1, width: nil, align: :left, overflow: width ? :clip : :visible,
             decoration: nil, decoration_color: nil, decoration_style: nil, decoration_width: nil)
      raise TypeError, "expected String content" unless content.is_a?(String)
      raise TypeError, "expected Integer size" unless size.is_a?(Integer)
      raise ArgumentError, "expected size in 1..256" unless size.between?(1, 256)

      label = content.dup.force_encoding(Encoding::UTF_8)
      unless label.bytesize.between?(1, 4096) && label.valid_encoding? && !label.match?(/[\p{Cc}\u2028\u2029]/)
        raise ArgumentError, "expected a single UTF-8 line of 1..4096 bytes without control characters"
      end
      raise ArgumentError, "invalid label alignment" unless %i[left center right].include?(align)
      raise ArgumentError, "invalid label overflow" unless %i[clip visible ellipsis].include?(overflow)

      box = {}
      if !width.nil?
        raise ArgumentError, "label width is too small" unless [dimension(width)].pack("f").unpack1("f").positive?

        box = { width:, align:, overflow: }
      elsif align != :left || overflow != :visible
        raise ArgumentError, "alignment or clipping requires a width"
      end
      add(:text, x, y, color, content: label.freeze, size:, opacity:, **box,
                                **text_line(decoration, decoration_color, decoration_style, decoration_width))
    end

    def polyline(points, color:, width: 1, dash: nil, opacity: 1, cap: nil, join: nil, miter_limit: nil)
      options = { points: geometry(points, 2), width: dimension(width), **stroke_shape(cap, join, miter_limit) }
      options[:dash] = dash_pattern(dash) unless dash.nil?
      add_shape(:polyline, color, opacity:, **options)
    end

    def polygon(points, fill:, opacity: 1, fill_rule: nil)
      add_shape(:polygon, fill, opacity:, points: geometry(points, 3), **fill_shape(fill_rule))
    end

    def finish
      Canvas.new(@width, @height, @shapes.freeze)
    end

    protected

    attr_accessor :depth

    private

    def nested
      raise ArgumentError, "clips and layers nest at most #{NESTING} deep" if depth >= NESTING

      inner = Drawing.new(@width, @height)
      inner.depth = depth + 1
      yield inner
      inner.finish.shapes
    end

    def border(width, color, style)
      if width.nil?
        raise ArgumentError, "a border needs a border_width" unless color.nil? && style.nil?

        return {}
      end
      raise ArgumentError, "a border needs a border_color" if color.nil?
      raise ArgumentError, "expected :solid or :dashed border" unless [nil, :solid, :dashed].include?(style)

      widths = width.is_a?(Array) ? width.map { |side| nonnegative(side) } : [nonnegative(width)] * 4
      raise ArgumentError, "expected a border width or [top, right, bottom, left]" unless widths.size == 4 && widths.any?(&:positive?)

      { border: { widths: widths.freeze, color: color_code(color), dashed: style == :dashed }.freeze }
    end

    def text_line(line, color, style, width)
      if line.nil?
        raise ArgumentError, "decoration details need a decoration" unless [color, style, width].all?(&:nil?)

        return {}
      end
      raise ArgumentError, "expected :underline or :strikethrough" unless %i[underline strikethrough].include?(line)
      raise ArgumentError, "expected :solid or :wavy decoration" unless [nil, :solid, :wavy].include?(style)
      raise ArgumentError, "only an underline can be wavy" if style == :wavy && line != :underline

      details = { line:, width: dimension(width.nil? ? 1 : width), wavy: style == :wavy }
      details[:color] = color_code(color) unless color.nil?
      { decoration: details.freeze }
    end

    def stroke_shape(cap, join, miter_limit)
      raise ArgumentError, "expected :butt, :square or :round cap" unless cap.nil? || %i[butt square round].include?(cap)
      raise ArgumentError, "expected :miter, :round or :bevel join" unless join.nil? || %i[miter round bevel].include?(join)

      line = { cap:, join:, miter_limit: miter_limit.nil? ? nil : bounded(miter_limit, 1..100) }.compact
      line.empty? ? {} : { line: line.freeze }
    end

    def fill_shape(rule)
      raise ArgumentError, "expected :even_odd or :non_zero" unless rule.nil? || %i[even_odd non_zero].include?(rule)

      rule ? { fill_rule: rule } : {}
    end

    def ramp(to, angle, start, stop, space, from_opacity, to_opacity)
      raise ArgumentError, "expected :srgb or :oklab" unless %i[srgb oklab].include?(space)

      first = bounded(start, 0..1)
      stops = { to: color_code(to), angle: bounded(angle, 0..360), start: first, stop: bounded(stop, first..1), space: }
      stops[:from_opacity] = from_opacity unless bounded(from_opacity, 0..1) == 1
      stops[:to_opacity] = to_opacity unless bounded(to_opacity, 0..1) == 1
      stops
    end

    def bounded(value, range)
      raise ArgumentError, "expected value in #{range}" unless range.cover?(coordinate(value))

      value
    end

    def nonnegative(value)
      raise ArgumentError, "expected nonnegative distance" if coordinate(value).negative?

      value
    end

    def geometry(points, minimum)
      raise TypeError, "expected Array of points" unless points.is_a?(Array)
      raise ArgumentError, "expected #{minimum}..4096 points" unless points.size.between?(minimum, 4096)

      points.map do |pair|
        raise ArgumentError, "expected [x, y]" unless pair.is_a?(Array) && pair.size == 2

        [coordinate(pair[0]), coordinate(pair[1])].freeze
      end.freeze
    end

    def coordinate(value)
      raise TypeError, "expected Integer or Float" unless value.is_a?(Integer) || value.is_a?(Float)
      raise ArgumentError, "invalid canvas coordinate" unless value.abs <= 16_777_216

      value
    end

    def dimension(value)
      # GPUI represents pixels as f32. Half its smallest subnormal rounds to zero.
      raise ArgumentError, "expected positive dimension" unless coordinate(value) > 2.0**-150

      value
    end

    def add(kind, x, y, color, **attributes)
      add_shape(kind, color, x: coordinate(x), y: coordinate(y), **attributes)
    end

    def color_code(color)
      raise TypeError, "expected String color" unless color.is_a?(String)
      raise ArgumentError, "expected #RRGGBB" unless /\A#[a-fA-F0-9]{6}\z/.match?(color)

      color[1..].hex
    end

    def add_shape(kind, color, **attributes)
      if attributes.key?(:opacity) && bounded(attributes[:opacity], 0..1) == 1 && kind != :shadow
        attributes.delete(:opacity)
      end
      @shapes << attributes.merge(kind: kind, color: color_code(color)).freeze
      nil
    end
  end

  class Builder
    def canvas(width:, height:)
      raise ArgumentError, "canvas requires a drawing block" unless block_given?

      drawing = Drawing.new(width, height)
      yield drawing
      append(drawing.finish)
    end
  end
end
