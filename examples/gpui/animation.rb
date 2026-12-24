# frozen_string_literal: true
require "gpui"

phase = GPUI.state(0)
damping = GPUI.state(14.0)
dragging = false
# @type var finish_drag: GPUI::pointer_handler
finish_drag = ->(event) { dragging = false if event.button == :left }
arrow = GPUI::SpriteAsset.new(<<~SVG)
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
    <path d="M21 12a9 9 0 1 1-4-7.5" fill="none" stroke="black" stroke-width="2" stroke-linecap="round"/>
    <path d="M16 1L21 8L13 8Z"/>
  </svg>
SVG
GPUI.run(title: "Hello Animation", size: [700, 460]) do |ui|
  ui.column(gap: 14, style: GPUI.style(padding: 20, align: :center)) do |panel|
    panel.opacity_sequence(key: "title", values: [0.0, 1.0, 0.55, 1.0], duration_ms: 450, easing: :ease_in_out) do |title|
      title.text("Hello Animation", size: 24, weight: :bold)
    end
    panel.text("Target phase #{phase.value}: click rapidly to redirect momentum")
    panel.interactive(on_press: ->(e) { phase.value = (phase.value + 1) % 3 if e.button == :left },
                      style: GPUI.style(width: 320, padding_x: 50, padding_y: 12, background: "#f1f3f4")) do |box|
      box.spring(key: "position", target: 98 * phase.value, damping: damping.value) do |dot|
        dot.column(style: GPUI.style(width: 24, height: 24, radius: 12, background: "#3b82f6")) {}
      end
      box.spring_phase(key: "progress", target: phase.value, damping: damping.value,
                       stops: [[48, "#f97316"], [224, "#22c55e"], [96, "#a855f7"]]) do |bar|
        bar.column(style: GPUI.style(height: 24)) {}
      end
    end
    panel.text(format("Drag damping: %.1f (ratio %.2f)", damping.value, damping.value / (2 * Math.sqrt(170))))
    panel.interactive(on_press: ->(e) do
                        dragging = e.button == :left
                        damping.value = 2.0 + 30 * (e.x / 224).clamp(0.0, 1.0) if dragging
                      end,
                      on_move: ->(e) do
                        dragging = false if e.button != :left
                        damping.value = 2.0 + 30 * (e.x / 224).clamp(0.0, 1.0) if dragging
                      end,
                      on_release: finish_drag, on_release_out: finish_drag) do |track|
      track.canvas(width: 224, height: 24) do |c|
        x = 7 + 7 * (damping.value - 2)
        c.rect(0, 10, 224, 4, fill: "#d1d5db")
        c.rect(0, 10, x, 4, fill: "#3b82f6")
        c.circle(x, 12, 7, fill: "#2563eb")
      end
    end
    panel.sprite(arrow, size: 80, color: "#2563eb", motion: :rotate, period_ms: 2000, easing: :bounce)
    panel.text("Other Panel", style: GPUI.style(background: "#f1f3f4", border: "#b8bec6", padding: 12))
  end
end
