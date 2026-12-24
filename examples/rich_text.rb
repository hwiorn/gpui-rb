require "gpui"

GPUI.run(title: "Rich text") do |ui|
  ui.rich_text(size: 20) do |line|
    line.span("Status: ")
    line.span("Ready", color: "#265fa8", weight: :bold)
    line.span(" · All systems online", italic: true)
  end
end
