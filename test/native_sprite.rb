# frozen_string_literal: true

require "gpui"

asset = GPUI::SpriteAsset.new('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0L8 4L0 8Z"/></svg>')
session = GPUI::Session.new do |ui|
  %i[retained rerender].each do |mode|
    ui.sprite(asset, motion: :rotate, period_ms: 2000, mode: mode, color: "#265fa8")
    ui.sprite(asset, motion: :pulse, period_ms: 1750, mode: mode, color: "#16a34a", max_fps: 60)
  end
end
require "gpui/gpui_native"
frame = JSON.parse(session.snapshot)
GPUI.send(:native_validate, JSON.generate(frame))
frame.fetch("children").first["period_ms"] = 0
begin
  GPUI.send(:native_validate, JSON.generate(frame))
  abort "invalid sprite accepted"
rescue ArgumentError
  puts "native SVG sprites accepted; zero period rejected"
end
