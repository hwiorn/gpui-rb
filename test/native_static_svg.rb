# frozen_string_literal: true

require "gpui"
require "gpui/gpui_native"

frame = JSON.parse(GPUI::Session.new do |ui|
  ui.svg(File.expand_path("../examples/gpui/media/sail-0.svg", __dir__), tint: "#024ACF", rotation: -45.5)
end.snapshot)
GPUI.send(:native_validate, JSON.generate(frame))
original = frame["children"].first
[{ "rotation" => 361 }, { "rotation" => -361 }, { "tint" => 0x1000000 }, { "tint" => -1 }].each do |invalid|
  frame["children"] = [original.merge(invalid)]
  begin
    GPUI.send(:native_validate, JSON.generate(frame))
    abort "accepted invalid SVG #{invalid}"
  rescue ArgumentError
    next
  end
end
puts "Validated static SVG options"
