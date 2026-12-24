# frozen_string_literal: true

require "gpui"

zoom = GPUI.state(100)
GPUI.run(title: "Zoom", size: [360, 180]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |panel|
    panel.slider("Zoom (%)", zoom, min: 50, max: 200, step: 10, width: 280)
    panel.text("Preview", size: 18 * zoom.value / 100)
    panel.button("Reset") { zoom.value = 100 }
  end
end
