# frozen_string_literal: true

require_relative "brush"

module GPUI
  FONT_WEIGHTS = %i[thin extra_light light normal medium semibold bold extra_bold black].freeze
  private_constant :FONT_WEIGHTS

  def self.font_weight(value)
    raise ArgumentError, "expected a weight: #{FONT_WEIGHTS.join(", ")}" unless FONT_WEIGHTS.include?(value)

    value
  end
  private_class_method :font_weight

  # Validate the less common Style options. Unset options stay nil and off the wire.
  module StyleDetails
    CURSORS = %i[arrow text crosshair closed_hand open_hand pointing_hand resize_left resize_right resize_left_right
                 resize_up resize_down resize_up_down resize_up_left_down_right resize_up_right_down_left
                 resize_column resize_row vertical_text not_allowed drag_link drag_copy context_menu].freeze
    CHOICES = {
      cursor: CURSORS, border_style: %i[solid dashed], position: %i[relative absolute],
      align_self: %i[start center end stretch baseline],
      align_content: %i[start center end stretch between around evenly],
      reverse: [true, false], overflow_x: %i[visible hidden], overflow_y: %i[visible hidden],
      visible: [true, false], weight: FONT_WEIGHTS,
      grid_column_min: %i[zero min_content max_content], grid_row_min: %i[zero min_content max_content],
      italic: [true, false, :oblique], decoration_style: %i[solid wavy]
    }.freeze
    PIXELS = {
      border_width_left: 0, border_width_right: 0, border_width_top: 0, border_width_bottom: 0,
      radius_top_left: 0, radius_top_right: 0, radius_bottom_left: 0, radius_bottom_right: 0,
      gap_x: 0, gap_y: 0, scrollbar_width: 0, decoration_width: 1
    }.freeze
    PADDING = %i[padding_left padding_right padding_top padding_bottom].freeze
    COLORS = %i[text_background decoration_color].freeze
    KEYS = [*CHOICES.keys, *PIXELS.keys, *PADDING, *COLORS, :aspect_ratio, :font_features, :font_fallbacks].freeze
    UNSET = KEYS.to_h { |key| [key, nil] }.freeze
    private_constant :UNSET

    module_function

    def check(options)
      unknown = options.keys - KEYS
      raise ArgumentError, "unknown keyword: #{unknown.map(&:inspect).join(", ")}" unless unknown.empty?

      UNSET.merge(options.to_h { |key, value| [key, value.nil? ? nil : option(key, value)] })
    end

    def option(key, value)
      if (allowed = CHOICES[key])
        raise ArgumentError, "invalid #{key}: expected #{allowed.join(", ")}" unless allowed.include?(value)
      elsif (minimum = PIXELS[key])
        raise ArgumentError, "invalid #{key}" unless value.is_a?(Integer) && value.between?(minimum, 65_535)
      elsif PADDING.include?(key)
        return padding(key, value)
      elsif COLORS.include?(key)
        return Brush.color(value)
      elsif key == :font_features
        return features(value)
      elsif key == :font_fallbacks
        return fallbacks(value)
      elsif !((value.is_a?(Integer) || value.is_a?(Float)) && value.positive? && value <= 65_535)
        raise ArgumentError, "invalid aspect_ratio"
      end
      value
    end

    def padding(key, value)
      return value if value.nil? || (value.is_a?(Integer) && value.between?(0, 65_535))

      percentage(value) || raise(ArgumentError, "invalid #{key}")
    end

    def percentage(value)
      return unless value.is_a?(String) && value.ascii_only? && /\A(?:0|[1-9]\d{0,2})(?:\.\d{1,6})?%\z/.match?(value)

      value.dup.freeze if value.to_f <= 100
    end

    # OpenType tags such as liga: false or ss01: 1.
    def features(value)
      raise ArgumentError, "expected font features" unless value.is_a?(Hash) && value.length.between?(1, 64)

      value.to_h do |tag, setting|
        tag = tag.to_s if tag.is_a?(Symbol)
        setting = setting ? 1 : 0 if [true, false].include?(setting)
        unless tag.is_a?(String) && /\A[A-Za-z0-9]{4}\z/.match?(tag) && setting.is_a?(Integer) && setting.between?(0, 65_535)
          raise ArgumentError, "invalid font feature"
        end

        [tag.dup.freeze, setting]
      end.freeze
    end

    def fallbacks(value)
      raise ArgumentError, "expected 1..16 fallback fonts" unless value.is_a?(Array) && value.length.between?(1, 16)

      value.map { |name| family(name) }.freeze
    end

    def family(name)
      raise ArgumentError, "expected font family" unless name.is_a?(String)

      name = name.dup.force_encoding(Encoding::UTF_8).freeze
      raise ArgumentError, "invalid font family" unless name.valid_encoding? && !name.strip.empty? && !name.match?(/[[:cntrl:]]/)

      name
    end
  end
  private_constant :StyleDetails
end
