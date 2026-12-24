require "gpui"

GPUI.run(title: "Styles", theme: :dark, density: :compact) do |ui|
  ui.row(gap: 4, style: GPUI.style(padding: 8)) do |r|
    r.text("Status", style: GPUI.style(color: "#aaccff"))
    r.button("OK", style: GPUI.style(radius: 8)) { puts "ok" }
  end
end
