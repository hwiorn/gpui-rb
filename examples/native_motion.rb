# frozen_string_literal: true

require "gpui"

target = GPUI.state(0)
paused = GPUI.state(false)
ramp = GPUI::Animation.sample(count: 41) { |t| Math.sin(t * Math::PI)**2 }
pulse = GPUI::Animation.new(duration_ms: 1800).with_easing(ramp).repeat_synced.with_max_fps(30)
intro = GPUI::Animation.new(duration_ms: 320).with_easing { |t| t * t * (3 - 2 * t) }
meter = GPUI::Animation.new(duration_ms: 1400).repeat.with_steps(8)
heading = GPUI.map_element do |child, body|
  body.row(gap: 6) do |row|
    child.mount(row)
    row.text("Live", size: 12, style: GPUI.style(color: "#127860"))
  end
end
stops = [
  GPUI.style(width: 112, background: "#265FA8"),
  GPUI.style(width: 336, background: "#127860"),
  GPUI.style(width: 216, background: "#814B91")
]

GPUI.run(title: "Motion controls", size: [432, 408]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 24)) do |panel|
    panel.with_animation(key: "signal", animation: pulse, map_element: heading,
                         from: GPUI.style(color: "#265FA8", opacity: 0.60),
                         to: GPUI.style(color: "#202124", opacity: 1.0)) do |label|
      label.text("Native motion", size: 20, weight: :bold)
    end

    panel.text("Target #{target.value + 1} of 3")
    panel.with_spring(key: "track", frames: stops, target: target.value, damping: 16,
                      playback: paused.value ? :paused : :running,
                      map_element: ->(element) do
                        GPUI.style(padding: 12, radius: (4 + 4 * element.position).round.clamp(0, 24))
                      end,
                      render_frame: ->(frame) do
                        frame.text(format("Phase %.2f", frame.position), size: 12, style: GPUI.style(color: "#FFFFFF"))
                      end) do |track|
      track.text(paused.value ? "Paused" : "Running", style: GPUI.style(color: "#FFFFFF"))
    end
    panel.row(gap: 6) do |actions|
      actions.button("Redirect") { target.value = (target.value + 1) % 3 }
      actions.button(paused.value ? "Resume" : "Pause") { paused.value = !paused.value }
    end

    panel.text("Eight steps per cycle")
    panel.with_animations(key: "timer", animations: [intro, meter], render_frame: ->(frame) do
      step = frame.segment.zero? ? 0 : (1 + (8 * frame.progress).floor).clamp(1, 8)
      frame.column(gap: 6) do |detail|
        detail.text(step.zero? ? "Starting" : format("Step %d of 8", step))
        detail.content do |body|
          body.measured_canvas(style: GPUI.style(width: 344, height: 8),
                               prepaint: ->(bounds) { bounds.width * step / 8 }) do |pen, bounds, width|
            pen.rect(0, 0, bounds.width, bounds.height, fill: "#E3E7EB", radius: 3)
            pen.rect(0, 0, width, bounds.height, fill: "#265FA8", radius: 3) if width.positive?
          end
          body.button("Jump to target #{1 + step % 3}", focus_key: :jump) { target.value = step % 3 }
        end
      end
    end)
  end
end
