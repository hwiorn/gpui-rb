# frozen_string_literal: true

require "gpui"

message = GPUI.state("Compare a click with Tab or Shift-Tab.")
blue = GPUI.style(background: "#2563eb", hover: "#1d4ed8", color: "#ffffff", border: "#2563eb",
                  border_width: 4, padding: 12, text_align: :center)

GPUI.run(title: "Focus visibility", size: [620, 490]) do |ui|
  ui.column(gap: 16, style: GPUI.style(padding: 24, background: "#f3f4f6", color: "#111827")) do |page|
    page.text("Focus visibility", size: 24, weight: :bold)
    page.text(message.value, style: GPUI.style(padding: 12, background: "#dbeafe", color: "#1e3a8a"))
    page.text("1. Yellow border on any focus", weight: :bold)
    page.button("Always visible", style: blue, tab_index: 1, focus: "#fbbf24") do
      message.value = "Activated: Always visible"
    end
    page.text("2. Green border on keyboard focus", weight: :bold)
    page.button("Keyboard only", style: blue, tab_index: 2, focus_visible: "#10b981") do
      message.value = "Activated: Keyboard only"
    end
    page.text("3. Yellow with a pointer, green with the keyboard", weight: :bold)
    page.button("Both styles", style: blue, tab_index: 3, focus: "#fbbf24", focus_visible: "#10b981") do
      message.value = "Activated: Both styles"
    end
  end
end
