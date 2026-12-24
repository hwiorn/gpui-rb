require "gpui"

GPUI.run(title: "Line chart") do |ui|
  ui.canvas(width: 240, height: 120) do |c|
    c.polygon([[12, 108], [12, 87], [84, 43], [156, 65], [228, 12], [228, 108]], fill: "#e3e7eb")
    c.polyline([[12, 87], [84, 43], [156, 65], [228, 12]], color: "#265fa8", width: 2)
  end
end
