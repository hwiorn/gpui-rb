# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

class NativeMediaTest < Minitest::Test
  ART = File.expand_path("../examples/gpui/media", __dir__)
  PNG = File.join(ART, "ridge-00.png")
  SVG = '<svg viewBox="0 0 16 16"><rect width="12" height="9"/></svg>'

  def nodes(&block)
    JSON.parse(GPUI::Session.new(&block).snapshot).fetch("children")
  end

  def test_image_style_and_retention
    cache, icon = nodes do |ui|
      ui.image_cache(:tiles, capacity: 2) do |grid|
        grid.img(PNG, fit: :cover, grayscale: true, loading: "Loading", fallback: "No preview")
      end
      ui.image(PNG, cache: :logo)
    end
    assert_equal 2, cache["capacity"]
    image = cache.dig("child", "children", 0)
    assert_equal ["cover", true, "Loading", "No preview"], image.values_at("fit", "grayscale", "loading", "fallback")
    assert_kind_of Integer, image["id"]
    assert_equal "logo", icon["cache"]
    assert_includes GPUI::Image.extensions, "webp"
    assert_includes GPUI::Image.extensions_for(:default), "svg"
    assert_raises(ArgumentError) { GPUI::Image.extensions_for(:custom) }
  end

  def test_fits_and_gif
    children = nodes do |ui|
      %i[contain cover fill scale_down none].each { |fit| ui.image(PNG, fit:) }
      ui.gif(File.join(ART, "daylight.gif"), fit: :cover, grayscale: true)
    end
    assert_equal %w[contain cover fill scale_down none cover], children.map { |node| node.fetch("fit") }
    assert children.last.fetch("grayscale")
  end

  def test_shape_only_svg_and_animation
    node = nodes do |ui|
      ui.svg_data(SVG, scale: [1.2, 0.8], translate: [4, -3], alpha: 0.7, rotation: 30, duration_ms: 800)
    end.first
    assert_equal SVG, node.fetch("source")
    assert_equal [[1.2, 0.8], [4, -3], 0.7, 800], node.fetch("transform").values_at("scale", "translate", "alpha", "duration_ms")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.svg_data('<svg viewBox="0 0 9 9"><image href="https://example.org"/></svg>') } }
  end

  def test_surface_fit
    data = "\x7F".b * 6
    node = nodes { |ui| ui.surface(width: 2, height: 2, nv12: data, fit: :cover, size: [120, 90]) }.first
    assert_equal ["cover", [120, 90]], node.values_at("fit", "size")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.surface(width: 2, height: 2, nv12: data, size: [0, 9]) } }
  end

  def test_reject_invalid_options
    GPUI.build do |ui|
      [{fit: :stretch}, {grayscale: 1}, {cache: ""}, {loading: false}, {fallback: "x\0y"}].each do |options|
        assert_raises(ArgumentError) { ui.image(PNG, **options) }
      end
      assert_raises(ArgumentError) { ui.image_cache(:tiles, capacity: 0) {} }
      [{scale: [1, 0]}, {translate: [1, Float::INFINITY]}, {alpha: 2}, {duration_ms: 0}].each do |options|
        assert_raises(ArgumentError) { ui.svg_data(SVG, **options) }
      end
    end
  end
end

require "gpui/testing"

class NativeMediaTest
  def test_same_window_needs_unique_image_cache_ids
    assert_raises(ArgumentError) do
      nodes do |ui|
        ui.image(PNG, cache: :cover)
        ui.image(PNG, cache: "cover")
      end
    end
  end

  def test_demo_changes_image_style
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/native_media.rb", __dir__))
    driver.press("Grayscale")
    driver.press("Cover")
    assert_includes driver.snapshot, '"grayscale":true'
    assert_includes driver.snapshot, '"fit":"cover"'
  ensure
    driver&.close
  end
end

class NativeMediaTest
  def test_timed_svg_tracks_and_static_assets
    icon, spin = nodes do |ui|
      ui.svg_data(SVG, duration_ms: 700, from: { scale: [0.4, 0.5], alpha: 0.2, rotation: -30 },
                  rotation: 45, translate: [8, 6], alternate: false, max_fps: 24, easing: :linear,
                  scale_easing: :quadratic, translation_easing: :ease_in_out,
                  rotation_easing: :ease_out_quint, alpha_easing: :heartbeat)
      ui.svg(File.join(ART, "sail-0.svg"), spin: true, duration_ms: 2000)
    end
    tracks = icon.fetch("transform")
    assert_equal [-30, 0.2], tracks.fetch("from").values_at("rotation", "alpha")
    assert_equal [false, 24, "linear", "quadratic", "ease_in_out", "ease_out_quint", "heartbeat"],
                 tracks.values_at("alternate", "max_fps", "easing", "scale_easing", "translation_easing", "rotation_easing", "alpha_easing")
    assert spin.dig("transform", "spin")
    refute spin.dig("transform", "alternate")
    assert_equal 45, icon["rotation"]
  end

  def test_bad_media_tracks
    GPUI.build do |ui|
      [{from: {scale: [0, 0]}}, {from: {bad: 9}}, {from: {rotation: nil}}, {alpha_easing: :wrong}, {spin: 1}, {max_fps: 0},
       {max_fps: 241}, {alternate: "yes"}, {from: {alpha: Float::NAN}}, {spin: true, rotation: 30}].each do |options|
        assert_raises(ArgumentError) { ui.svg_data(SVG, duration_ms: 600, **options) }
      end
      assert_raises(ArgumentError) { ui.svg_data(SVG, alternate: false) }
      assert_raises(ArgumentError) { ui.svg_data("https://example.org/sail.svg") }
      assert_raises(ArgumentError) { ui.svg("https://example.org/sail.svg") }
    end
  end
end
