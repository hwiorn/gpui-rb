# frozen_string_literal: true

module GPUI
  Spring = Data.define(:key, :property, :target, :damping, :child, :stops)
  OpacitySequence = Data.define(:key, :values, :duration_ms, :child, :repeat, :easing)

  class Builder
    def spring(key:, target:, property: :left, damping: 14, &block)
      raise ArgumentError, "unknown spring property" unless %i[left width].include?(property)

      key = transition_key(key)
      target = transition_number(target, property == :width ? 0 : -65_535, 65_535)
      damping = transition_number(damping, 1, 64)
      child = Builder.layout(:column, 0, @button_style, Style.new, &block)
      append(Spring.new(key, property, target, damping, child, nil))
    end

    def spring_phase(key:, target:, stops:, damping: 14, &block)
      key = transition_key(key)
      raise ArgumentError, "expected 2..33 stops" unless stops.is_a?(Array) && stops.size.between?(2, 33)

      target = transition_number(target, 0, stops.size - 1)
      damping = transition_number(damping, 1, 64)
      frames = stops.map do |stop|
        raise ArgumentError, "expected [width, color]" unless stop.is_a?(Array) && stop.size == 2

        width, color = stop
        raise ArgumentError, "expected #RRGGBB" unless color.is_a?(String) && /\A#[0-9a-fA-F]{6}\z/.match?(color)

        [transition_number(width, 0, 65_535), color[1..].hex].freeze
      end.freeze
      child = Builder.layout(:column, 0, @button_style, Style.new, &block)
      append(Spring.new(key, :phase, target, damping, child, frames))
    end

    def opacity_sequence(key:, values:, duration_ms:, repeat: false, easing: :linear, &block)
      key = transition_key(key)
      raise TypeError, "repeat must be boolean" unless repeat.equal?(true) || repeat.equal?(false)
      raise ArgumentError, "unknown opacity easing" unless %i[linear ease_in_out].include?(easing)
      raise ArgumentError, "expected 2..33 values" unless values.is_a?(Array) && values.size.between?(2, 33)
      unless duration_ms.is_a?(Integer) && duration_ms.between?(1, 60_000)
        raise ArgumentError, "expected duration 1..60000 per step"
      end
      frames = values.map { |value| transition_number(value, 0, 1) }.freeze
      child = Builder.layout(:column, 0, @button_style, Style.new, &block)
      append(OpacitySequence.new(key, frames, duration_ms, child, repeat, easing))
    end

    private

    def transition_key(key)
      unless key.is_a?(String) && /\A[a-zA-Z0-9_.-]{1,64}\z/.match?(key)
        raise ArgumentError, "expected a stable transition key"
      end
      key.dup.freeze
    end

    def transition_number(value, low, high)
      unless (value.is_a?(Integer) || value.is_a?(Float)) && value.between?(low, high)
        raise ArgumentError, "expected a number in #{low}..#{high}"
      end
      value
    end
  end

  class Session
    private

    def encode_transition(node)
      raise ArgumentError, "duplicate transition key" if @transition_keys.key?(node.key)

      @transition_keys[node.key] = true
      return encode_motion(node) if node.is_a?(Motion)

      effect = node.is_a?(Spring) ? :spring : :opacity_sequence
      node.to_h.compact.merge(kind: :transition, effect:, child: encode(node.child))
    end
  end
end
