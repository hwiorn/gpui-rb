# frozen_string_literal: true

require "gpui"

ocean = GPUI.state(false)
hint = GPUI.tooltip(description: "Apply the ocean palette", delay_ms: 180, hoverable: true,
                    style: GPUI.style(padding: 10), gap: 6) do |tip|
  tip.text("Ocean palette", weight: :bold)
  tip.row(gap: 3) do |swatches|
    ["#173753", "#265FA8", "#58AAC4"].each do |color|
      swatches.canvas(width: 48, height: 20) { |canvas| canvas.rect(0, 0, 48, 20, fill: color) }
    end
  end
  tip.button("Apply palette") { ocean.value = true }
end

hovered = GPUI.state(false)

GPUI.run(title: "Palette preview", size: [380, 240]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 16)) do |panel|
    panel.text("Palette preview", weight: :bold, size: 18)
    panel.div(group: "palette", display: :row, gap: 8) do |row|
      row.button("Ocean", tooltip: hint, in_focus: "#D7E9FE", group_active: ["palette", "#C4DAF8"],
                 hover_mode: :independent, on_hover: ->(inside) { hovered.value = inside }) { ocean.value = true }
      row.button("Reset", tooltip: "Restore neutral colors") { ocean.value = false }
    end
    panel.interactive_text do |line|
      line.span("Palette: ", tooltip: "Preview before applying")
      line.link("Ocean", tooltip: hint) { ocean.value = true }
    end
    panel.text(hovered.value ? "Keep the pointer here for a preview." : "Hover over Ocean to preview.")
    panel.text(ocean.value ? "Ocean" : "Neutral",
               style: GPUI.style(background: ocean.value ? "#173753" : "#444444", color: "#FFFFFF", padding: 8))
  end
end
