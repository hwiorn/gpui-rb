require "gpui"

selection = GPUI.state("Drop here")
GPUI.run(title: "Drag and drop") do |ui|
  ui.draggable("apple") { |source| source.text("Apple") }
  ui.drop_target(on_drop: ->(item) { selection.value = item }) do |target|
    target.text(selection.value)
  end
end
