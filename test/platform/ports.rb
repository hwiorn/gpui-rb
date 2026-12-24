# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"

# No OS application is linked into this in-memory platform. Exercise the actual
# Ruby entrypoints (including multi-window groups), not only the JSON schema.
examples = File.expand_path("../../examples", __dir__)
paths = Dir[File.join(examples, "{gpui,awesome_gpui}", "*.rb")].sort
abort "unexpected number of ports" unless paths.size == 51
paths.concat(%w[container_query image_cache pixel_surface].map { |name| File.join(examples, "#{name}.rb") })
# A non-empty view tree is not enough: the native scene must contain paint.
minimum = {
  "hello_world" => { "quads" => 7 },
  "paths_bench" => { "paths" => 2_000 },
  "svg" => { "mask_sprites" => 3 },
  "svg_animation" => { "mask_sprites" => 200 },
  "image" => { "color_sprites" => 2 },
  "image_gallery" => { "color_sprites" => 30 },
  "image_loading" => { "color_sprites" => 1 },
  "animation" => { "mask_sprites" => 1 },
  "image_cache" => { "color_sprites" => 1 },
  "gif_viewer" => { "color_sprites" => 1 },
  "shadow" => { "shadows" => 1 },
  "gradient" => { "paths" => 1 },
  "painting" => { "paths" => 1 },
  "pixel_surface" => { "color_sprites" => 1 }
}
counts = []
name = nil
GPUI.define_singleton_method(:native_run) do |frames|
  wait_images = minimum.fetch(name, {}).key?("color_sprites") && name != "pixel_surface"
  scenes = JSON.parse(test_draw_windows(frames, wait_images))
  raise "expected one scene per window" if scenes.empty? || scenes.size != frames.size

  scenes.each do |scene|
    raise "blank scene" unless scene.values.sum.positive?
    minimum.fetch(name, {}).each do |kind, required|
      raise "expected #{required} #{kind}, got #{scene}" if scene.fetch(kind) < required
    end
  end
  counts << scenes.size
end
paths.each do |path|
  name = File.basename(path, ".rb")
  before = counts.size
  begin
    load path, true
    raise "expected one group" unless counts.size == before + 1
  rescue StandardError => error
    warn "Failed to draw #{path}: #{error.message}"
    raise
  end
end
puts "Painted #{paths.size} programs (#{counts.sum} windows) with GPUI's in-memory platform"
