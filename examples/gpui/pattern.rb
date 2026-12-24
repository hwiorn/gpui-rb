# frozen_string_literal: true
require "gpui"

GPUI.run(title: "Pattern Example", size: [600, 600]) do |ui|
  ui.center do |center|
    center.column(gap: 12, style: GPUI.style(align: :center)) do |samples|
      samples.text("Pattern Example", size: 20)
      outline = GPUI.style(border: "#0000ff")
      samples.column(style: outline) do |box|
        box.canvas(width: 54, height: 72) do |c|
          4.times { |i| c.pattern(0, 18 * i, 54, 18, color: "#ff0000", stripe: 4.5, gap: i == 3 ? 9 : 4.5) }
        end
      end
      samples.column(style: outline.merge(GPUI.style(background: "#d6ffd6"))) do |box|
        box.text("Elements the same height should align")
        box.canvas(width: 256, height: 194) do |c|
          %w[#ff0000 #00ff00 #0000ff #ffff00].each_with_index do |color, i|
            c.pattern(0, i * 56, 256, i == 3 ? 26 : 56, color: color, stripe: 56.0 / 6, gap: 56.0 / 6)
          end
        end
      end
      samples.column(style: outline.merge(GPUI.style(width: 240, height: 40, background: "#ff0000"))) {}
      samples.column(style: outline) do |box|
        box.canvas(width: 240, height: 40) { |c| c.gradient(0, 0, 240, 40, angle: 45, from: "#ff0000", to: "#0000ff") }
      end
    end
  end
end
