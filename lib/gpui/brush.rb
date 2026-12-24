# frozen_string_literal: true

module GPUI
  module Brush
    module_function

    def color(value)
      unless value.is_a?(String) && value.encoding.ascii_compatible? && value.valid_encoding? &&
             /\A#[\da-fA-F]{6}(?:[\da-fA-F]{2})?\z/.match?(value)
        raise ArgumentError, "expected #RRGGBB or #RRGGBBAA"
      end

      value.dup.freeze
    end

    # Preserve the legacy integer schema for RGB, including zero. An explicit
    # tag keeps transparent black distinct from opaque black on the wire.
    def pixels(value)
      hex = value[1..].hex
      value.length == 7 ? hex : { rgba: hex }
    end

    def number(value, range, name)
      unless (value.is_a?(Integer) || value.is_a?(Float)) && range.cover?(value)
        raise ArgumentError, "invalid #{name}: expected #{range}"
      end

      value
    end

    def background(value)
      case value
      when Gradient, Pattern, Checkerboard then value
      when Hash then Gradient.new(**value)
      else color(value)
      end
    end

    def shadows(value)
      values = value.is_a?(Array) ? value : [value]
      raise ArgumentError, "expected up to 16 shadows" if values.size > 16

      values.map do |item|
        case item
        when Shadow then item
        when Hash then Shadow.new(**item)
        else raise ArgumentError, "expected a GPUI::Shadow or shadow options"
        end
      end.freeze
    end
  end
  private_constant :Brush

  Gradient = Data.define(:from, :to, :angle, :start, :stop, :space) do
    def initialize(from:, to:, angle: 0, start: 0, stop: 1, space: :srgb)
      Brush.number(angle, 0..360, :angle)
      Brush.number(start, 0..1, :start)
      Brush.number(stop, start..1, :stop)
      raise ArgumentError, "expected :srgb or :oklab" unless %i[srgb oklab].include?(space)

      super(from: Brush.color(from), to: Brush.color(to), angle:, start:, stop:, space:)
    end

    def pixels
      { kind: :gradient, from: Brush.pixels(from), to: Brush.pixels(to), angle:, start:, stop:, space: }
    end
  end

  Pattern = Data.define(:color, :stripe, :gap) do
    def initialize(color:, stripe: 1, gap: 4)
      # GPUI packs both 255-scaled pattern distances into one u32.
      Brush.number(stripe, 0.01..255, :stripe)
      Brush.number(gap, 0.01..255, :gap)
      super(color: Brush.color(color), stripe:, gap:)
    end

    def pixels
      { kind: :pattern, color: Brush.pixels(color), stripe:, gap: }
    end
  end

  Checkerboard = Data.define(:color, :size) do
    def initialize(color:, size: 8)
      Brush.number(size, 0.01..65_535, :size)
      super(color: Brush.color(color), size:)
    end

    def pixels
      { kind: :checkerboard, color: Brush.pixels(color), size: }
    end
  end

  Shadow = Data.define(:color, :dx, :dy, :blur, :spread, :inset) do
    def initialize(color: "#00000040", dx: 0, dy: 0, blur: 0, spread: 0, inset: false)
      Brush.number(dx, -65_535..65_535, :dx)
      Brush.number(dy, -65_535..65_535, :dy)
      Brush.number(blur, 0..65_535, :blur)
      Brush.number(spread, -65_535..65_535, :spread)
      raise ArgumentError, "expected boolean inset" unless inset.equal?(true) || inset.equal?(false)

      super(color: Brush.color(color), dx:, dy:, blur:, spread:, inset:)
    end

    def pixels
      { kind: :shadow, color: Brush.pixels(color), dx:, dy:, blur:, spread:, inset: }
    end
  end

  def self.gradient(**options)
    Gradient.new(**options)
  end

  def self.pattern(**options)
    Pattern.new(**options)
  end

  def self.checkerboard(**options)
    Checkerboard.new(**options)
  end

  def self.shadow(**options)
    Shadow.new(**options)
  end
end
