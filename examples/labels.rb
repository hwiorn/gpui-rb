# frozen_string_literal: true

require "gpui"

stages = ["Design", "Build", "Test"]
hours = [12, 24, 8]
selected = GPUI.state(0)
row_height = 40
# @type var point: GPUI::pointer_handler
point = ->(e) do
  index = (e.y / row_height).floor
  selected.value = index if index.between?(0, stages.size - 1) && index != selected.value
end
# @type var navigate: GPUI::key_handler
navigate = ->(e) do
  case e.key
  when "home" then selected.value = 0
  when "end" then selected.value = stages.size - 1
  when "up" then selected.value = [0, selected.value - 1].max
  when "down" then selected.value = [stages.size - 1, selected.value + 1].min
  end
end

GPUI.run(title: "Project hours", size: [404, 270], density: :comfortable) do |ui|
  ui.text("Weekly effort", size: 20, weight: :bold)
  ui.interactive(on_move: point, on_press: point, on_key_down: navigate,
                 style: GPUI.style(width: 360, height: row_height * stages.size)) do |area|
    area.canvas(width: 360, height: row_height * stages.size) do |pen|
      stages.each_with_index do |stage, index|
        y = index * row_height
        value = hours.fetch(index)
        active = selected.value == index
        pen.rect(0, y, 360, row_height, fill: active ? "#f1f3f4" : "#ffffff")
        pen.text(8, y + 12, stage, color: "#202124")
        pen.rect(84, y + 12, value * 9, 16, fill: active ? "#265fa8" : "#b8bec6")
        pen.text(316, y + 12, value.to_s, color: "#202124")
      end
    end
  end
  ui.text("#{stages.fetch(selected.value)} · #{hours.fetch(selected.value)} hours", weight: :bold)
  ui.text("Point to a row, or use Tab and the arrow keys.", size: 12)
end
