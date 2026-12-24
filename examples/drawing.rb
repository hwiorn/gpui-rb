require "gpui"

GPUI.run(title: "Canvas") do |ui|
  ui.canvas(width: 220, height: 120) do |c|
    c.rect(0, 0, 220, 120, fill: "#f1f3f4")
    c.line(12, 95, 110, 54, color: "#202124", width: 2)
    c.line(110, 54, 208, 25, color: "#202124", width: 2)
    c.circle(110, 54, 6, fill: "#265fa8")
  end
end
