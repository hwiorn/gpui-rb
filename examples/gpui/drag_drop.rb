# frozen_string_literal: true

require "gpui"

items = { "Blue" => "#265fa8", "Red" => "#b3261e", "Green" => "#147545" }
selection = GPUI.state("")
box = GPUI.style(border_width: 2, align: :center, justify: :center, radius: 4)
GPUI.run(title: "Drag and drop", size: [550, 400]) do |ui|
  ui.column(gap: 24, style: GPUI.style(align: :center, justify: :center, grow: 1)) do |page|
    page.text("Drag a color to the target", size: 20)
    page.row(gap: 16) do |row|
      items.each_with_index do |(name, color), index|
        row.draggable(name, style: box.with(width: 128, height: 128, border: color)) do |source|
          source.text("Item (#{index})", style: GPUI.style(color: color))
        end
      end
    end
    picked = selection.value
    color = items.fetch(picked, "#202124")
    target = box.with(width: 416, height: 96, border: color, background: picked.empty? ? "#ffffff" : color)
    page.drop_target(on_drop: ->(name) { selection.value = name if items.key?(name) }, style: target) do |area|
      if picked.empty?
        area.text("Drop items here")
      else
        area.text("Item #{items.keys.index(picked)} · #{picked}", style: GPUI.style(color: "#ffffff"))
      end
    end
  end
end
