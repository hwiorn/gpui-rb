# frozen_string_literal: true
require "gpui"

arrow = GPUI::SpriteAsset.new(<<~SVG)
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
    <path d="M21 12a9 9 0 1 1-4-7.5" fill="none" stroke="black" stroke-width="2" stroke-linecap="round"/>
    <path d="M16 1L21 8L13 8Z"/>
  </svg>
SVG
ring = GPUI::SpriteAsset.new(<<~SVG)
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">
    <circle cx="8" cy="8" r="5" fill="none" stroke="black" stroke-width="1.5"/>
  </svg>
SVG
retained = GPUI.state(!ARGV.include?("--rerender"))
fps_index = ARGV.index("--max-fps")
cap = fps_index ? Integer(ARGV.fetch(fps_index + 1)) : nil

GPUI.run(title: "SVG Animation", size: [720, 480]) do |ui|
  # @type var mode: GPUI::sprite_mode
  mode = retained.value ? :retained : :rerender
  ui.column(gap: 12, style: GPUI.style(padding: 16)) do |stack|
    stack.row(gap: 16, style: GPUI.style(align: :center)) do |bar|
      bar.button(retained.value ? "Mode: retained scene" : "Mode: re-render") { retained.value = !retained.value }
      bar.text("100 spinners + 100 pulses")
    end
    stack.grid(columns: 20, gap: 8) do |spinners|
      100.times do
        spinners.sprite(arrow, color: "#3b82f6", motion: :rotate, period_ms: 2000, mode: mode, max_fps: cap)
      end
    end
    stack.grid(columns: 20, gap: 8) do |pulses|
      100.times do
        pulses.column(style: GPUI.style(width: 24, height: 24, align: :center, justify: :center)) do |cell|
          cell.column(style: GPUI.style(left: 9, top: 9, width: 6, height: 6, radius: 3, background: "#16a34a")) {}
          cell.sprite(ring, size: 16, color: "#16a34a", motion: :pulse, period_ms: 1750, mode: mode, max_fps: cap)
        end
      end
    end
  end
end
