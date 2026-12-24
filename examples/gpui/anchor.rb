# frozen_string_literal: true

require "gpui"

# @type var cells: Array[[String, :top_left | :top_center | :top_right | :left_center | :right_center | :bottom_left | :bottom_center | :bottom_right, Integer, Integer]]
cells = [
  ["Top left", :top_left, 0, 0], ["Top center", :top_center, 60, 0], ["Top right", :top_right, 120, 0],
  ["Left center", :left_center, 120, -32], ["Right center", :right_center, 0, -32],
  ["Bottom left", :bottom_left, 0, -65], ["Bottom center", :bottom_center, 60, -65],
  ["Bottom right", :bottom_right, 120, -65]
]
current = GPUI.state("")
tile = GPUI.style(width: 120, height: 65, text_align: :center, padding_y: 18,
                  background: "#ffffff", border: "#202124", hover: "#e3e7eb")
tip = GPUI.style(background: "#202124", color: "#ffffff", radius: 4, padding: 6, min_width: 110)

GPUI.run(title: "Popover with Anchor", size: [750, 600]) do |ui|
  ui.center(gap: 24) do |page|
    page.text("Popover with Anchor", size: 22, weight: :bold)
    page.text("Hover over an edge or activate a button.")
    page.grid(columns: 3, gap: 24, style: GPUI.style(width: 408)) do |grid|
      cells.each_with_index do |(label, corner, x, y), index|
        grid.text("") if index == 4
        grid.column do |cell|
          cell.button(label, style: tile, on_hover: ->(entered) {
            if entered
              current.value = label
            elsif current.value == label
              current.value = ""
            end
          }) { current.value = current.value == label ? "" : label }
          if current.value == label
            cell.deferred do |layer|
              layer.anchored(x: x, y: y, anchor: corner, position_mode: :local, fit: :snap) do |popup|
                popup.text("#{label} anchor", style: tip)
              end
            end
          end
        end
      end
    end
  end
end
