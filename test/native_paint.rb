# frozen_string_literal: true

require "gpui"

# The caller preloads the extension or the in-memory GPUI test driver.
paint_frame = JSON.parse(GPUI::Session.new do |ui|
  ui.canvas(width: 96, height: 64) { |pen| pen.rect(5, 6, 40, 32, fill: "#ffffff") }
end.snapshot)
shapes = paint_frame.dig("children", 0, "shapes")
box = shapes.first.merge("radius" => 7)
ramp = { "color" => 0x222222, "to" => 0xffffff, "angle" => 90, "space" => "oklab", "start" => 0.5, "stop" => 0.5 }
shapes << box.merge(ramp, "kind" => "gradient")
shapes << ramp.merge("kind" => "gradient_polygon", "points" => [[1, 2], [3, 4], [6, 5]])
shapes << box.merge("kind" => "pattern", "stripe" => 4.5, "gap" => 3.5)
shapes << box.merge("kind" => "shadow", "dx" => -1, "dy" => 5, "blur" => 4, "spread" => 1,
                    "opacity" => 0.5, "inset" => true)
GPUI.send(:native_validate, JSON.generate(paint_frame))
[
  [0, "opacity", 1.1], [0, "radius", -1], [1, "color", 0x1000000], [1, "to", -1], [1, "angle", 361],
  [1, "space", "unknown"], [1, "stop", 0.4], [1, "start", -0.1], [2, "points", [[1, 2], [3, 4]]],
  [2, "points", [[0, 0]] * 4097], [2, "points", [[0, 0], [4, 3], [2, 16_777_217]]],
  [3, "stripe", 0.0001], [3, "stripe", 256], [3, "gap", -1], [3, "height", 0], [3, "color", 0xffffff + 1],
  [4, "opacity", -0.1], [4, "blur", -1], [4, "dx", 16_777_217], [4, "inset", 1]
].each do |index, key, invalid|
  shape = shapes[index]
  shapes[index] = shape.merge(key => invalid)
  begin
    GPUI.send(:native_validate, JSON.generate(paint_frame))
    abort "invalid #{shape.fetch('kind')} #{key} accepted"
  rescue ArgumentError
    # Invalid wire data must be rejected before the paint callback.
  ensure
    shapes[index] = shape
  end
end
GPUI.send(:native_validate, JSON.generate(paint_frame))
puts "native gradient, pattern and shadow frames accepted; invalid paint fields rejected"
