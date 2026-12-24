# frozen_string_literal: true

require "gpui"

panel = GPUI.style(background: "#505050", border: "#0000ff", border_width: 1,
                   align: :center, justify: :center, grow: 1)
GPUI.run(title: "Hello, World!", size: [500, 500]) do |ui|
  ui.div(display: :column, gap: 12, style: panel) do |card|
    card.text("Hello, World!", size: 22, style: GPUI.style(color: "#ffffff"))
    card.div(display: :row, gap: 8) do |palette|
      %w[#ff0000 #00ff00 #0000ff #ffff00 #000000 #ffffff].each do |color|
        edge = color == "#ffffff" ? "#000000" : "#ffffff"
        swatch = GPUI.style(width: 32, height: 32, background: color, radius: 6,
                            border: edge, border_width: 1)
        palette.div(style: swatch, tooltip: color)
      end
    end
  end
end
