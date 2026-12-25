# frozen_string_literal: true

module GPUI
  class Slider
    RADIUS = 6

    def initialize(state, min, max, step, width, accent, &changed)
      raise TypeError, "expected numeric state" unless state.is_a?(State) && [Integer, Float].any? { |type| state.value.is_a?(type) }

      @decimal = state.value.is_a?(Float)
      unless [min, max, step].all? { |number| number.is_a?(Integer) || (@decimal && number.is_a?(Float)) }
        raise TypeError, "expected #{@decimal ? 'numeric' : 'integer'} bounds and step"
      end
      raise ArgumentError, "expected finite numbers" unless [state.value, min, max, step].all?(&:finite?)
      raise ArgumentError, "invalid slider range" unless min < max && state.value.between?(min, max)
      raise ArgumentError, "step must be positive" unless step.positive?
      raise ArgumentError, "invalid slider width" unless width.is_a?(Integer) && width.between?(13, 65_535)
      raise ArgumentError, "invalid slider accent" unless accent.is_a?(String) && /\A#[0-9a-fA-F]{6}\z/.match?(accent)

      @state, @width, @accent, @changed = state, width, accent.dup.freeze, changed
      @min, @max, @step = [min, max, step].map { |number| exact(number) }
    end

    def draw(ui, disabled)
      length = @width - RADIUS * 2
      position = length * (exact(@state.value) - @min).fdiv(@max - @min)
      ui.canvas(width: @width, height: 24) do |track|
        track.rect(RADIUS, 10, length, 4, fill: "#b8bec6")
        track.rect(RADIUS, 10, position, 4, fill: @accent) if position.positive? && !disabled
        track.circle(RADIUS + position, 12, RADIUS, fill: disabled ? "#b8bec6" : @accent)
      end
    end

    def point(event)
      return unless event.button == :left

      length = @width - RADIUS * 2
      offset = (event.x - RADIUS).clamp(0, length).to_r * (@max - @min) / length
      lower = @min + offset.div(@step) * @step
      upper = [lower + @step, @max].min
      select(2 * (offset + @min) < lower + upper ? lower : upper)
    end

    def key(event)
      return if event.alt || event.control || event.platform

      # The end point remains reachable even when the last interval is shorter.
      stop = (exact(@state.value) - @min).div(@step)
      case event.key
      when "left", "down"
        stop -= 1 if @min + stop * @step == exact(@state.value)
        select([@min, @min + stop * @step].max)
      when "right", "up" then select([@min + (stop + 1) * @step, @max].min)
      when "home" then select(@min)
      when "end" then select(@max)
      end
    end

    private

    # Count in the decimals the caller wrote, so ten steps of 0.1 make exactly 1.0.
    def exact(number) = number.is_a?(Float) ? number.to_s.to_r : number

    def select(value)
      value = value.to_f if @decimal
      return if @state.value == value

      @state.value = value
      @changed&.call(value)
    end
  end
  private_constant :Slider

  class Builder
    def slider(label, value, min:, max:, step: 1, width: 180, disabled: false, accent: "#265fa8",
               focus_key: nil, &changed)
      validate_form_label(label)
      raise TypeError, "expected boolean disabled" unless [true, false].include?(disabled)

      control = Slider.new(value, min, max, step, width, accent, &changed)
      owner = normalize_focus_key(focus_key) || BoundFocus.new(:slider, value)
      column(gap: 3) do |box|
        box.text("#{label}: #{value.value}")
        if disabled
          control.draw(box, true)
        else
          point = control.method(:point).to_proc
          box.interactive(on_press: point, on_move: point, on_key_down: control.method(:key).to_proc,
                          focus_key: owner, style: Style.new(width:, height: 24)) { |ui| control.draw(ui, false) }
        end
      end
    end
  end
end
