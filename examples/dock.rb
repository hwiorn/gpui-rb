require "gpui"

dock = GPUI::Dock.new([["Files", "Search"], ["Preview"]])
GPUI.run(title: "Dock") do |ui|
  ui.dock(dock) { |pane, name| pane.text("Current tab: #{name}") }
end
