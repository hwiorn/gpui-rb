# frozen_string_literal: true
require "gpui"

session = GPUI::Session.new do |ui|
  ui.spring(key: "box", target: 80) do |box|
    box.opacity_sequence(key: "fade", values: [0, 1, 0.6], duration_ms: 250) { |face| face.text("Move") }
  end
end
require "gpui/gpui_native"
frame = JSON.parse(session.snapshot)
GPUI.send(:native_validate, JSON.generate(frame))
frame.fetch("children").first["damping"] = 0
begin
  GPUI.send(:native_validate, JSON.generate(frame))
  abort "invalid transition accepted"
rescue ArgumentError
  puts "native transition accepted; unsafe damping rejected"
end
