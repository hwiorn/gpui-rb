# frozen_string_literal: true
require "gpui"
require "json"
s = GPUI::Session.new do |ui|
  ui.deferred(priority: 2) do |d|
    d.anchored(anchor: :bottom_right, attach: [1,2,12,34], corner: :left_center,
               fit: :snap, margin: 5, on_mouse_down_out: -> {}) { |p| p.text("Popup") }
  end
  ui.anchored(x: 3, y: -3.5, position_mode: :local) { |p| p.text("Target") }
end
begin
  original = s.snapshot
  GPUI.send(:native_validate, original)
  [
    [true, "priority", -1], [true, "priority", 65_536], [true, "child", nil],
    [false, "child", {}], [false, "margin", -1], [false, "margin", 16_777_217],
    [false, "fit", "switch"], [false, "offset", [0]], [false, "offset", [-16_777_217, 3]],
    [false, "position", [0,1]], [false, "attach", [0,0,0,2]], [false, "attach", [1,2,3]],
    [false, "anchor", "center"], [false, "corner", "bad"], [false, "outside", -1],
    [false, "position_mode", "screen"]
  ].each do |outer,key,bad|
    frame = JSON.parse(original)
    t = frame.fetch("children").first
    (outer ? t : t.fetch("child"))[key] = bad
    begin
      GPUI.send(:native_validate, JSON.generate(frame))
      abort "invalid native layer field accepted: #{key} #{bad.inspect}"
    rescue ArgumentError
      next
    end
  end
  puts "Layer frame accepted; 16 malformed child and placement fields rejected"
ensure
  s.close
end
