# frozen_string_literal: true
require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"

art = File.expand_path("../../examples/gpui/media", __dir__)
session = GPUI::Session.new do |ui|
  status = ui.image_status(gap: 2) do |panel|
    panel.text("Preview", weight: :bold)
    panel.text("Not ready", size: 10)
  end
  %w[ridge-01.png daylight.gif].each do |name|
    ui.image_bytes(File.binread(File.join(art, name)), loading: status, fallback: status)
  end
end
frame = session.snapshot
GPUI.native_validate(frame)
[{"bytes" => "xx"}, {"bytes" => "5041"}, {"bytes" => "424d0"}, {"path" => "x"},
 {"cache" => "photos"}, {"fallback" => {"kind" => "button"}}, {"loading" => ""}].each do |bad|
  forged = JSON.parse(frame)
  forged.fetch("children").first.merge!(bad)
  begin
    GPUI.native_validate(JSON.generate(forged))
    abort "accepted invalid image: #{bad}"
  rescue ArgumentError
    next
  end
end
abort "expected memory test platform" unless GPUI::TEST_PLATFORM
scenes = []
original = GPUI.method(:native_run)
begin
  GPUI.define_singleton_method(:native_run) do |frames|
    raise "unexpected image window count" unless frames.size == 1

    scenes << JSON.parse(test_draw_windows(frames, true)).fetch(0)
  end
  [File.binread(File.join(art, "ridge-01.png")), "\x89PNG\r\n\x1a\n".b].each do |bytes|
    GPUI.run do |ui|
      error = ui.image_status(style: GPUI.style(background: "#DBE9FF", width: 100, height: 62)) do |panel|
        panel.text("No preview", weight: :bold)
      end
      ui.image_bytes(bytes, fallback: error, style: GPUI.style(width: 140, height: 100))
    end
  end
ensure
  GPUI.define_singleton_method(:native_run, original)
end
abort "missing encoded image paint" unless scenes.first.fetch("color_sprites").positive?
# The test platform may omit glyph sprites. The panel's solid background
# must paint one additional quad, exclusively in the failing case.
abort "missing decode failure panel" unless scenes.last.fetch("quads") == scenes.first.fetch("quads") + 1 &&
                                            scenes.last.fetch("color_sprites").zero?
puts "Verified encoded image sources and status panels"
