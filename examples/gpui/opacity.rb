# frozen_string_literal: true
require "gpui"

opacity = GPUI.state(1.0)
GPUI.run(title: "Opacity", size: [500, 500]) do |ui|
  ui.column(style: GPUI.style(background: "#e0e0e0", width: 500, height: 500, align: :center, justify: :center)) do |page|
    page.text("This is background text.", size: 20, style: GPUI.style(color: "#0000ff"))
    page.interactive(on_press: ->(_) do
      opacity.value = 0.0
      GPUI.tasks.animate(opacity, to: 1.0, duration: 200.0 / 60)
    end, style: GPUI.style(left: 32, top: 32, width: 436, height: 436, background: "#ffffff", opacity: opacity.value)) do |pane|
      pane.column(gap: 18, style: GPUI.style(align: :center, padding: 24)) do |content|
        content.text("Opacity Panel (Click to test)", size: 20, style: GPUI.style(color: "#0000ff"))
        content.column(style: GPUI.style(background: "#0000ff", width: 300, padding: 20, align: :center)) do |box|
          box.text(format("opacity: %.1f", opacity.value),
                   style: GPUI.style(background: "#000000", color: "#ffffff", padding: 8))
        end
        content.row(gap: 6) do |icons|
          %w[🎊 ✈️ 🎉 🎈 🎁 🎂].each { |icon| icons.text(icon, size: 28) }
        end
        content.canvas(width: 90, height: 90) do |c|
          c.polygon([[12, 45], [12, 11], [40, 33], [78, 11], [78, 45]], fill: "#202124")
          c.circle(45, 51, 34, fill: "#202124")
          [29, 61].each { |x| c.circle(x, 48, 5, fill: "#ffffff") }
          c.polygon([[40, 58], [50, 58], [45, 64]], fill: "#ffaacc")
        end
      end
    end
  end
end
