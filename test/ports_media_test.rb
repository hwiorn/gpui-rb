# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class PortsMediaTest < Minitest::Test
  ROOT = File.expand_path("../examples/gpui", __dir__)

  def open_app(name)
    @app = GPUI::Testing::Driver.load(File.join(ROOT, "#{name}.rb"))
  end

  def teardown
    @app&.close
  end

  def nodes(kind, node = JSON.parse(@app.snapshot))
    current = node["kind"] == kind ? [node] : []
    current + [*node["children"], node["child"]].compact.flat_map { |child| nodes(kind, child) }
  end

  def test_gif_preflight_and_repeated_paths
    gif = File.join(ROOT, "media/daylight.gif")
    images = GPUI.build { |ui| 2.times { ui.gif(gif) } }.children
    assert_equal [gif, gif], images.map(&:path)
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.gif(gif.sub(".gif", ".png")) } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.gif(nil) } }
  end

  def test_gif_viewer
    open_app("gif_viewer")
    gif = nodes("image").first.fetch("path")
    assert_operator File.binread(gif).scan("\x21\xF9\x04".b).size, :>, 1
    @app.press("Show still")
    assert_match(/\.png$/, nodes("image").first.fetch("path"))
    @app.press("Animate")
    assert_equal gif, nodes("image").first.fetch("path")
  end

  def test_image
    open_app("image")
    assert nodes("image").any? { |n| n.fetch("path").end_with?(".jpg") }
    refute_empty nodes("svg")
    assert nodes("image").any? { |n| n["style"]["width"] && !n["style"]["height"] }
    before = nodes("image").map { |n| n["path"] }
    @app.press("Next image")
    refute_equal before, nodes("image").map { |n| n["path"] }
  end

  def test_image_cache
    @app = GPUI::Testing::Driver.load(File.expand_path("../image_cache.rb", ROOT))
    first = nodes("image").first.fetch("path")
    @app.press("Next")
    refute_equal first, nodes("image").first.fetch("path")
    @app.press("Previous")
    assert_equal first, nodes("image").first.fetch("path")
    assert_equal 0, nodes("image_cache").first["generation"]
    @app.press("Reset cache")
    assert_equal 1, nodes("image_cache").first["generation"]
    assert_equal first, nodes("image").first.fetch("path")
  end

  def test_image_gallery
    open_app("image_gallery")
    first = nodes("image")
    assert_equal 60, first.size
    @app.press("Next photos")
    refute_equal first, nodes("image")
    assert_equal [1, 0], nodes("image_cache").map { |n| n.fetch("generation") }
    assert @app.text?("Shown: 60")
    assert @app.text?("Keep 30 most recent   /   24 hits   ·   36 reads")
  end

  def test_lru_clear_and_missing_asset
    cache = GPUI::GalleryCache.new(capacity: 2)
    a, b, c = Dir["#{ROOT}/media/*.png"].sort.first(3)
    one = cache.fetch(a)
    two = cache.fetch(b)
    assert_same one, cache.fetch(a)
    cache.fetch(c)
    refute_same two, cache.fetch(b)
    assert_equal 2, cache.size
    assert_raises(ArgumentError) { cache.fetch("#{ROOT}/media/missing.png") }
    assert_equal 2, cache.size
    cache.clear
    assert_equal 0, cache.size
  end

  def test_image_loading
    open_app("image_loading")
    assert @app.text?("Loading")
    @app.press("Finish now")
    assert_equal 2, nodes("image").size
    assert @app.text?("Unavailable")
    @app.press("Retry")
    assert @app.text?("Loading")
  end

  def test_static_svg_contract
    path = File.join(ROOT, "media", "sail-0.svg")
    frame = GPUI::Session.new do |ui|
      ui.svg(path)
      ui.vector_image(path, tint: "#1234AB", rotation: -30.5)
    end.snapshot
    original, tinted = JSON.parse(frame)["children"]
    assert_equal %w[kind source style], original.keys.sort
    assert_equal 0x1234ab, tinted["tint"]
    assert_equal(-30.5, tinted["rotation"])
    ["red", "#123", false].each { |tint| assert_raises(ArgumentError) { GPUI.build { |ui| ui.svg(path, tint:) } } }
    ["90", 361, Float::NAN].each { |rotation| assert_raises(ArgumentError) { GPUI.build { |ui| ui.svg(path, rotation:) } } }
  end

  def test_svg
    open_app("svg")
    icons = nodes("svg")
    assert_equal 1, icons.map { |n| n["source"] }.uniq.size
    assert_equal 3, icons.map { |n| n["tint"] }.uniq.size
    @app.press("Rotate")
    assert_equal [45], nodes("svg").map { |n| n["rotation"] }.uniq
    @app.press("Enlarge")
    assert_operator nodes("svg").first["style"]["width"], :>, icons.first["style"]["width"]
  end
end
