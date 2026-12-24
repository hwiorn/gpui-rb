# frozen_string_literal: true
require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"

# allium:GPUI/ScopeImages
png = File.expand_path("../../examples/gpui/media/ridge-01.png", __dir__)
registry = GPUI::ImageRegistry.new.register("rb") { File.binread(png) }
original = GPUI.method(:native_run)
scenes = []
begin
  GPUI.define_singleton_method(:native_run) do |frames|
    GPUI.native_validate(frames.fetch(0))
    scenes << JSON.parse(test_draw_windows(frames, true)).fetch(0)
  end
  [__FILE__, "#{png}.missing"].each do |path|
    GPUI.run do |ui|
      status = ui.image_content(style: GPUI.style(background: "#DBE9FF", width: 110, height: 62)) do |panel|
        panel.row { |row| row.text("Not available") }
      end
      ui.img(path, registry: registry, fallback: status, style: GPUI.style(width: 140, height: 100))
    end
  end
  abort "registered source did not paint" unless scenes.first.fetch("color_sprites").positive?
  abort "missing fallback paint" unless scenes.last.fetch("quads") > scenes.first.fetch("quads") &&
                                        scenes.last.fetch("color_sprites").zero?

  GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab enter]) }
  [true, false].each do |missing|
    hits = []
    GPUI.run do |ui|
      unavailable = ui.image_content do |panel|
        panel.row { |row| row.button("Retry") { hits << :retry } }
      end
      ui.image(missing ? "#{png}.missing" : png, fallback: unavailable, style: GPUI.style(width: 140, height: 100))
      ui.button("Next") { hits << :next }
    end
    abort "unexpected image focus traversal: #{hits}" unless hits == [missing ? :retry : :next]
  end
ensure
  GPUI.define_singleton_method(:native_run, original)
end
puts "Verified registered image, missing-file fallback and active image focus"
