# frozen_string_literal: true

require "gpui"

clicks = GPUI.state(0)
surface = GPUI.style(background: "#22262b", color: "#d7dae0", padding: 6, align: :center)
button = GPUI.style(background: "#22262b", hover: "#3c404c", color: "#d7dae0", padding_x: 12, padding_y: 6)

GPUI.run(title: "Active state", size: [240, 86]) do |ui|
  ui.row(gap: 12, style: surface) do |row|
    row.button("Click me", style: button, active: "#2d3139") { clicks.value += 1 }
    row.text("Clicks: #{clicks.value}")
  end
end
