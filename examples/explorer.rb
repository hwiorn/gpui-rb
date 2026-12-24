# frozen_string_literal: true

require "gpui"

tree = GPUI::Tree.new(["Assets", "Reports"]) do |path|
  path.length == 1 ? ["Active", "Archived"] : []
end
title = GPUI.state("Choose a category")
selected = GPUI.state(0)
model = GPUI::TableModel.new(["Record"], count: 100_000) { |index| ["Item #{index}"] }

GPUI.run(title: "Explorer") do |ui|
  ui.virtual_tree(tree, title: "Category", height: 120) { |path| title.value = path.join("/") }
  ui.text(title.value)
  ui.virtual_table(model, selected: selected) { |index| title.value = "Item #{index}" }
end
