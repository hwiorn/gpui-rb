# frozen_string_literal: true

require "gpui"

load_percent = GPUI.state(62)
meter = GPUI::Interactivity.new(
  request_layout: ->(style) { [style.width || 288, 32] },
  prepaint: ->(frame) { (frame.bounds.width - 2 * (frame.style.padding_x || 0.0)) * load_percent.value / 100.0 }
) do |pen, frame, progress|
  color = frame.style.hovered ? "#127860" : "#265FA8"
  inset = frame.style.padding_y || 0.0
  pen.rect(frame.style.padding_x || 0.0, inset, progress, frame.bounds.height - 2 * inset,
           fill: color, radius: 3) if progress.positive?
end

GPUI.run(title: "A custom meter", size: [336, 204]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 24)) do |panel|
    panel.text("Workspace storage", size: 20, weight: :bold)
    panel.text("#{load_percent.value}% used")
    panel.custom_element(key: :meter, interactivity: meter,
                         style: GPUI.style(width: 288, padding: 4, background: "#E6EDF5", hover: "#DBEEE9", radius: 6))
    panel.row(gap: 8) do |row|
      row.button("Clear") { load_percent.value = 0 }
      row.button("Add 10%") { load_percent.value = [100, load_percent.value + 10].min }
    end
  end
end
