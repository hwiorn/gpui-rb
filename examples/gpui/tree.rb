# frozen_string_literal: true

require "gpui"

# Bound recursion for the JSON bridge. Paint the remaining inner bands in one canvas.
depth = (Integer(ENV.fetch("GPUI_TREE_DEPTH", "50"), exception: false) || 50).clamp(0, 74)
colors = ["#FF0000", "#0000FF", "#00FF00", "#FFFF00"]
# @type var nest: ^(GPUI::Builder, Integer) -> void
nest = lambda do |ui, level|
  size = 300 - 4 * level
  if level == 45
    ui.canvas(width: size, height: size) do |paint|
      (depth - level + 1).times do |offset|
        side = size - 4 * offset
        paint.rect(offset * 2, offset * 2, side, side, fill: colors.fetch((depth - level - offset) % 4))
      end
    end
  else
    style = GPUI.style(background: colors.fetch((depth - level) % 4), padding: 2, width: size, height: size)
    ui.column(style:) { |inner| nest.call(inner, level + 1) if level < depth }
  end
end

GPUI.run(title: "Nested tree", size: [300, 300]) { |ui| nest.call(ui, 0) }
