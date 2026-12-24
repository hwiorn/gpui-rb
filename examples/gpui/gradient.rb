# frozen_string_literal: true
require "gpui"

oklab = GPUI.state(true)
GPUI.run(title: "Gradient Examples", size: [720, 680]) do |ui|
  # @type var space: :oklab | :srgb
  space = oklab.value ? :oklab : :srgb
  ui.column(gap: 12, style: GPUI.style(padding: 16)) do |stack|
    stack.row(style: GPUI.style(justify: :between, align: :center)) do |header|
      header.text("Gradient Examples", size: 20, weight: :bold)
      header.button(oklab.value ? "Oklab" : "sRGB", style: GPUI.style(background: "#000000", color: "#ffffff")) do
        oklab.value = !oklab.value
      end
    end
    red, blue, green, yellow, white = "#ff0000", "#0000ff", "#00ff00", "#ffff00", "#ffffff"
    stack.row(gap: 12) do |pair|
      [red, blue].each do |color|
        tile = GPUI.style(width: 338, height: 72, radius: 12, background: color, align: :center,
                          justify: :center, hover: GPUI.style(background: GPUI.pattern(color: color)))
        pair.div(display: :row, style: tile) { |cell| cell.text("Solid Color", style: GPUI.style(color: white)) }
      end
    end
    starts = [red, red, green, green, red, blue, green, yellow]
    ends = [blue, green, blue, yellow, white, white, white, white]
    stack.grid(columns: 4, gap: 12) do |grid|
      [45, 135, 225, 315, 0, 90, 180, 360].each_with_index do |angle, i|
        fill = GPUI.gradient(from: starts.fetch(i), to: ends.fetch(i), angle:, space:)
        grid.div(style: GPUI.style(height: 72, radius: 12, background: fill))
      end
    end
    stack.div(style: GPUI.style(width: 688, height: 72, radius: 12,
                                background: { from: green, to: yellow, start: 0.05, stop: 0.95, space: }))
    stack.div(style: GPUI.style(width: 688, height: 72, radius: 12,
                                background: GPUI.gradient(from: blue, to: red, angle: 90, start: 0.05, stop: 0.95, space:)))
    stack.row(gap: 12) do |pair|
      pair.div(style: GPUI.style(width: 338, height: 72, radius: 12,
                                 background: GPUI.gradient(from: blue, to: red, angle: 90, start: 0.5, stop: 0.5, space:)))
      pair.div(style: GPUI.style(width: 338, height: 72, radius: 12,
                                 background: GPUI.gradient(from: green, to: blue, angle: 180, stop: 0.5, space:)))
    end
    stack.canvas(width: 688, height: 72) do |pen|
      pen.gradient_polygon([[68, 66], [148, 16], [540, 16], [620, 66]], from: red, to: blue, angle: 180, space:)
    end
  end
end
