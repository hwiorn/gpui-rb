# frozen_string_literal: true

require "gpui"

cities = GPUI::Picker.new(["Berlin", "Boston", "Seoul", "Tokyo"], selected: GPUI.state("Seoul"))
GPUI.run(title: "City search") do |ui|
  ui.picker("City", cities, height: 180) { |chosen| puts "Selected: #{chosen}" }
  ui.button("Clear search") { cities.query.value = "" }
end
