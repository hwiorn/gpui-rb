# frozen_string_literal: true

require "gpui"
require "gpui/gpui_native"

session = GPUI::Session.new do |ui|
  ui.interactive_text do |line|
    line.span("🙂")
    line.link("e\u0301") {}
    line.link("Next") {}
  end
end
frame = JSON.parse(session.snapshot)
GPUI.send(:native_validate, JSON.generate(frame))
links = frame.fetch("children").first.fetch("links")
[["start", 2], ["end", 5], ["end", 4], ["end", 8], ["end", 100]].each do |key, value|
  old = links.first.fetch(key)
  links.first[key] = value
  begin
    GPUI.send(:native_validate, JSON.generate(frame))
    abort "invalid interactive text range accepted: #{key}=#{value}"
  rescue ArgumentError
    links.first[key] = old
  end
end
puts "Interactive text: Unicode links accepted, invalid byte and grapheme boundaries rejected"
