require "gpui"

active = GPUI.state(0)
checked = GPUI.state(false)
selection = GPUI.state("None")
model = GPUI::TableModel.new(["ID", "Name"], count: 100_000, page_size: 8) do |i|
  [i.to_s, "Item #{i}"]
end

GPUI.run(title: "Controls") do |ui|
  ui.tabs(["Items", "Settings"], active)
  if active.value.zero?
    ui.text("Selected: #{selection.value}")
    ui.table(model) { |index| selection.value = index.to_s }
  else
    ui.checkbox("Show details", checked)
    ui.text("Page #{model.page + 1}") if checked.value
  end
end
