# frozen_string_literal: true

module GPUI
  class SpriteAsset
    attr_reader :source

    def initialize(markup)
      raise TypeError, "expected SVG markup" unless markup.is_a?(String)

      @source = SvgSource.parse(markup.dup.force_encoding("UTF-8"))
      freeze
    end
  end

  Sprite = Data.define(:source, :motion, :period_ms, :color, :size, :mode, :max_fps, :easing)

  class Builder
    def sprite(asset, motion:, period_ms:, color:, size: 24, easing: (motion == :pulse ? :ease_out_quint : :linear),
               mode: :retained, max_fps: nil)
      raise TypeError, "expected SpriteAsset" unless asset.instance_of?(SpriteAsset)
      raise ArgumentError, "unknown sprite motion" unless %i[rotate pulse].include?(motion)
      raise ArgumentError, "unknown sprite mode" unless %i[retained rerender].include?(mode)
      raise ArgumentError, "unknown sprite easing" unless %i[linear ease_in_out ease_out_quint bounce].include?(easing)
      raise ArgumentError, "invalid period" unless period_ms.is_a?(Integer) && period_ms.between?(1, 60_000)
      raise ArgumentError, "invalid size" unless size.is_a?(Integer) && size.between?(1, 512)
      unless max_fps.nil? || (max_fps.is_a?(Integer) && max_fps.between?(1, 240))
        raise ArgumentError, "invalid max_fps"
      end
      raise ArgumentError, "expected #RRGGBB" unless color.is_a?(String) && /\A#[0-9a-fA-F]{6}\z/.match?(color)

      append(Sprite.new(asset.source, motion, period_ms, color[1..].hex, size, mode, max_fps, easing))
    end
  end
end
