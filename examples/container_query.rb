# frozen_string_literal: true

require "gpui"

constrained = GPUI.state(false)
status = GPUI.state("Ready to track")

GPUI.run(title: "Delivery preview", size: [620, 300]) do |ui|
  narrow = constrained.value
  ui.button(narrow ? "Fill width" : "Limit width") { constrained.value = !narrow }
  ui.container_query(width: narrow ? 230 : nil, height: 160) do |box, width, height|
    compact = width < 360
    panel = GPUI.style(padding: 12, border: "#b8bec6", radius: 4)
    box.column(gap: 6, style: panel) do |card|
      card.text(compact ? "Delivery" : "Delivery overview", weight: :bold)
      card.text("Parcel 2038 · #{width} × #{height}")
      card.text("Seattle to Portland") unless compact
      card.button("Track parcel") { status.value = "Arriving Friday" }
    end
  end
  ui.text(status.value)
end
