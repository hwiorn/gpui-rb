# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"

abort "GPUI decoder registry changed" unless GPUI::Image.extensions == GPUI::Image.extensions_for(:default) && GPUI::Image.extensions_for(:default) == GPUI.native_image_extensions
path = File.expand_path("../../examples/gpui/media/ridge-00.png", __dir__)
session = GPUI::Session.new do |ui|
  ui.img(path, grayscale: true, fit: :cover, loading: "Loading", fallback: "No image", cache: :local)
  ui.image_cache(:collection, capacity: 2) { |cache| cache.image(path) }
  ui.surface(width: 2, height: 2, nv12: "x" * 6, size: [20, 40], fit: :fill)
  ui.svg_data('<svg viewBox="0 0 10 10"><circle cx="5" cy="5" r="3"/></svg>', alpha: 0.2, duration_ms: 1200,
              from: { rotation: 90 }, scale_easing: :heartbeat, rotation_easing: :linear, max_fps: 48)
  ui.svg_data('<svg viewBox="0 0 10 10"><circle cx="5" cy="5" r="3"/></svg>', spin: true, duration_ms: 600)
end
frame = session.snapshot
GPUI.native_validate(frame)
[[0, "fit", "stretch"], [0, "grayscale", "false"], [0, "loading", ""], [0, "cache", ""],
 [1, "capacity", 0], [2, "size", [0, 10]], [3, "transform", { scale: [1, 1], translate: [0, 0], alpha: 2 }]].each do |index, key, value|
  invalid = JSON.parse(frame)
  invalid.fetch("children").fetch(index)[key] = value
  begin
    GPUI.native_validate(JSON.generate(invalid))
    abort "accepted invalid #{key}"
  rescue ArgumentError
    next
  end
end
[{ "max_fps" => 0 }, { "alpha_easing" => "spring" }, { "from" => {} }, { "duration_ms" => nil }].each do |bad|
  invalid = JSON.parse(frame)
  invalid.fetch("children").fetch(3).fetch("transform").merge!(bad)
  begin
    GPUI.native_validate(JSON.generate(invalid))
    abort "accepted invalid timing #{bad}"
  rescue ArgumentError
    next
  end
end
puts "Verified image, cache, surface and SVG wire policy"
