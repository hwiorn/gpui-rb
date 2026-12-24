require "gpui"

GPUI.run(title: "Layers") do |ui|
  ui.column(style: GPUI.style(width: 260, height: 120, padding: 12, background: "#f1f3f4")) do |card|
    card.text("Messages", weight: :bold)
    badge = GPUI.style(left: 184, top: 8, padding: 6, radius: 4, opacity: 0.9,
                       background: "#265fa8", color: "#ffffff", border: "#ffffff", border_width: 2)
    card.text("New", style: badge)
  end
end
