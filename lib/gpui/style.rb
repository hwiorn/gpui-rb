# frozen_string_literal: true

require_relative "brush"
require_relative "style_details"

module GPUI
  # Taffy clamps explicit tracks beyond this limit. Reject rather than silently
  # changing the number of cells or the meaning of negative grid lines.
  GRID_TRACK_LIMIT = 10_000
  private_constant :GRID_TRACK_LIMIT

  Style = Data.define(:background, :color, :hover, :shadow, :border, :radius, :padding, :width, :height,
                      :min_width, :min_height, :max_width, :max_height, :grow, :align, :justify, :wrap, :font,
                      :left, :top, :opacity, :border_width, :padding_x, :padding_y, :text_align, :truncate,
                      :line_clamp, :decoration, :overflow, :right, :bottom, :margin, :margin_x, :margin_y,
                      :margin_left, :margin_right, :margin_top, :margin_bottom,
                      :flex_basis, :flex_shrink, :font_size, :line_height, :white_space,
                      :column_span, :column_start, :column_end,
                      :row_span, :row_start, :row_end, *StyleDetails::KEYS) do
    def initialize(background: nil, color: nil, hover: nil, shadow: nil, border: nil, radius: nil, padding: nil, width: nil, height: nil,
                   min_width: nil, min_height: nil, max_width: nil, max_height: nil,
                   grow: nil, align: nil, justify: nil, wrap: nil, font: nil,
                   left: nil, top: nil, opacity: nil, border_width: nil,
                   padding_x: nil, padding_y: nil, text_align: nil, truncate: nil,
                   line_clamp: nil, decoration: nil, overflow: nil,
                   right: nil, bottom: nil, margin: nil, margin_x: nil, margin_y: nil,
                   margin_left: nil, margin_right: nil, margin_top: nil, margin_bottom: nil,
                   flex_basis: nil, flex_shrink: nil, font_size: nil, line_height: nil, white_space: nil,
                   column_span: nil, column_start: nil, column_end: nil, row_span: nil, row_start: nil, row_end: nil, **details)
      details = StyleDetails.check(details)
      validate_grid_axis(:column, column_span, column_start, column_end)
      validate_grid_axis(:row, row_span, row_start, row_end)
      unless hover.nil?
        if hover.is_a?(Style)
          raise ArgumentError, "hover styles cannot contain hover" if hover.hover
        else
          hover = Brush.color(hover)
        end
      end
      colors = { background: background.nil? ? nil : Brush.background(background), hover:,
                 shadow: shadow.nil? ? nil : Brush.shadows(shadow),
                 color: color.nil? ? nil : Brush.color(color), border: border.nil? ? nil : Brush.color(border) }
      dimensions = { radius:, border_width: }
      dimensions.compact.each do |key, value|
        raise ArgumentError, "invalid #{key}" unless value.is_a?(Integer) && value.between?(0, 65535)
      end
      spaces = { padding:, padding_x:, padding_y: }
      spaces.each { |key, value| spaces[key] = StyleDetails.padding(key, value) }
      lengths = { width:, height:, min_width:, min_height:, max_width:, max_height:, flex_basis: }
      lengths.each { |key, value| lengths[key] = checked_length(key, value) }
      validate_range(:width, lengths[:min_width], lengths[:max_width])
      validate_range(:height, lengths[:min_height], lengths[:max_height])
      edges = { left:, top:, right:, bottom:, margin:, margin_x:, margin_y:,
                margin_left:, margin_right:, margin_top:, margin_bottom: }
      edges.compact.each do |key, value|
        next if value.equal?(:auto) || (value.is_a?(Integer) && value.between?(-65_535, 65_535))

        edges[key] = StyleDetails.percentage(value) || raise(ArgumentError, "invalid #{key}")
      end
      unless opacity.nil? || ((opacity.is_a?(Integer) || opacity.is_a?(Float)) && opacity.between?(0, 1))
        raise ArgumentError, "invalid opacity"
      end
      { grow:, flex_shrink: }.compact.each do |key, value|
        unless (value.is_a?(Integer) || value.is_a?(Float)) && value.between?(0, 65_535)
          raise ArgumentError, "invalid #{key}"
        end
      end
      { font_size:, line_height: }.compact.each do |key, value|
        raise ArgumentError, "invalid #{key}" unless value.is_a?(Integer) && value.between?(1, 65_535)
      end
      raise ArgumentError, "invalid white_space" unless white_space.nil? || %i[normal nowrap].include?(white_space)
      raise ArgumentError, "invalid align" unless align.nil? || %i[start center end stretch baseline].include?(align)
      raise ArgumentError, "invalid justify" unless justify.nil? || %i[start center end between around evenly].include?(justify)
      raise ArgumentError, "invalid text_align" unless text_align.nil? || %i[left center right].include?(text_align)
      raise ArgumentError, "invalid truncate" unless truncate.nil? || [true, false, :start, :middle, :end].include?(truncate)
      if !line_clamp.nil? && !(line_clamp.is_a?(Integer) && line_clamp.between?(1, 65_535))
        raise ArgumentError, "invalid line_clamp"
      end
      raise ArgumentError, "invalid decoration" unless decoration.nil? || %i[underline strikethrough].include?(decoration)
      raise ArgumentError, "invalid overflow" unless overflow.nil? || %i[visible hidden].include?(overflow)
      raise ArgumentError, "invalid wrap" unless wrap.nil? || [true, false, :reverse].include?(wrap)

      font = StyleDetails.family(font) unless font.nil?
      super(**colors, **dimensions, **spaces, **lengths, **edges, grow:, flex_shrink:, align:, justify:, wrap:, font:,
            font_size:, line_height:, white_space:, opacity:, text_align:, truncate:, line_clamp:, decoration:, overflow:,
            column_span:, column_start:, column_end:, row_span:, row_start:, row_end:, **details)
    end

    private def validate_grid_axis(axis, span, first, last)
      return if span.nil? && first.nil? && last.nil?

      unless span.nil? || (span.is_a?(Integer) && span.between?(1, GRID_TRACK_LIMIT))
        raise ArgumentError, "invalid #{axis}_span"
      end
      [first, last].compact.each do |line|
        unless line.is_a?(Integer) && line.abs.between?(1, GRID_TRACK_LIMIT + 1)
          raise ArgumentError, "invalid #{axis} line"
        end
      end
      return unless first && last

      raise ArgumentError, "specify a #{axis} span or both endpoints, not both" if span
      if first.positive? == last.positive? && first >= last
        raise ArgumentError, "#{axis} start must precede its end"
      end
    end

    def merge(other)
      return self if other.nil?
      raise TypeError, "expected GPUI::Style" unless other.is_a?(Style)

      Style.new(**to_h.merge(other.to_h.compact))
    end

    def pixels
      to_h.compact.to_h do |key, value|
        wire = case key
               when :shadow then value.map(&:pixels)
               when :font_features then value.to_a
               when :background, :color, :hover, :border, :text_background, :decoration_color
                 case value
                 when String then Brush.pixels(value)
                 when Style then { style: value.pixels }
                 else value.pixels
                 end
               else value
               end
        [key, wire]
      end
    end

    def rgb_pixels
      unless [background, color, hover, border, text_background, decoration_color].compact.all? { |value| value.is_a?(String) && value.length == 7 }
        raise ArgumentError, "this element only supports #RRGGBB"
      end

      pixels
    end

    private

    def checked_length(key, value)
      return value if value.nil? || value.equal?(:auto) || (Integer === value && value.between?(0, 65_535))

      StyleDetails.percentage(value) || raise(ArgumentError, "invalid #{key}")
    end

    # Mixed-unit bounds depend on the parent size; only like units can be compared here.
    def validate_range(axis, minimum, maximum)
      if Integer === minimum && Integer === maximum
        invalid = minimum > maximum
      elsif String === minimum && String === maximum
        invalid = minimum.to_f > maximum.to_f
      end
      raise ArgumentError, "invalid #{axis} range" if invalid
    end
  end

  def self.style(**options)
    Style.new(**options)
  end

  class Theme
    attr_reader :root, :button

    def initialize(background: "#ffffff", color: "#202124", button: nil)
      @root = Style.new(background:, color:)
      @button = Style.new(background: "#f1f3f4", color: "#202124", hover: "#e3e7eb",
                          border: "#b8bec6", radius: 4).merge(button)
      freeze
    end

    PRESETS = {
      plain: new,
      dark: new(background: "#17191c", color: "#ffffff",
                button: Style.new(background: "#30353b", color: "#ffffff", hover: "#424a54")),
      retro: new(background: "#c0c0c0", button: Style.new(radius: 0, background: "#c0c0c0",
                                                         border: "#444444", hover: "#dddddd"))
    }.freeze
    PADDING = { compact: 3, normal: 6, comfortable: 12 }.freeze

    def self.resolve(theme, density)
      theme = PRESETS.fetch(theme) { raise ArgumentError, "unknown theme" } unless theme.is_a?(Theme)
      padding = PADDING.fetch(density) { raise ArgumentError, "unknown density" }
      [theme.root, Style.new(padding: padding).merge(theme.button)]
    end
  end
end
