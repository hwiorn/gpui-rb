# frozen_string_literal: true

require "gpui"
require "gpui/gpui_native"

session = GPUI::Session.new do |ui|
  ui.image_cache("album") { |album| album.text("Photo library") }
end
frame = JSON.parse(session.snapshot)
GPUI.send(:native_validate, JSON.generate(frame))
scope = frame.fetch("children").first
[{ "generation" => -1 }, { "key" => "" }, { "key" => "a" * 129 }, { "child" => nil }].each do |changes|
  frame["children"] = [scope.merge(changes)]
  begin
    GPUI.send(:native_validate, JSON.generate(frame))
    abort "invalid image cache accepted: #{changes}"
  rescue ArgumentError
    next
  end
end
puts "Validated native image cache scope"
