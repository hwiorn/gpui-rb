# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

# allium:GPUI/ScopeImages
class NativeImageRegistryTest < Minitest::Test
  PNG = File.expand_path("../examples/gpui/media/ridge-01.png", __dir__)
  MISSING = File.join(__dir__, "not-an-image.png")

  def nodes(&block)
    JSON.parse(GPUI::Session.new(&block).snapshot).fetch("children")
  end

  def test_image_status_cannot_hide_an_interaction_inside_a_button_face
    [:fallback, :loading].each do |status|
      assert_raises(ArgumentError) do
        GPUI.build do |ui|
          controls = ui.image_content { |body| body.button("Other action") {} }
          ui.button("Preview", appearance: ->(body) { body.image(PNG, status => controls) }) {}
        end
      end
    end
  end

  def test_file_encoded_and_decoded_pixels_are_all_valid_button_visuals
    wire = nodes do |ui|
      face = lambda do |body|
        body.image(PNG)
        body.image_bytes(File.binread(PNG))
        body.cached_image(GPUI::CachePixels.new(width: 1, height: 1, bgra: "\x00\x00\x00\xff".b))
      end
      ui.button("Preview", appearance: face) {}
    end
    assert_equal %w[image image cached_image], wire.first.dig("appearance", "children").map { |n| n.fetch("kind") }
  end

  def test_explicit_registry_and_style
    seen = []
    registry = GPUI::ImageRegistry.new.register("RB") { |path| seen << path; File.binread(PNG) }
    assert_includes GPUI::Image.extensions_for(registry), "rb"
    refute_includes GPUI::Image.extensions_for(:default), "rb"
    style = GPUI::ImageStyle.new(fit: :cover, grayscale: true, loading: "Wait")
    photo, other = nodes do |ui|
      photo = ui.img(__FILE__, registry: registry, image_style: style)
      assert_equal style, photo.image_style
      ui.image(PNG, image_style: photo.image_style, grayscale: false)
    end
    assert_equal [File.expand_path(__FILE__)], seen
    assert_equal File.binread(PNG), [photo["bytes"]].pack("H*")
    assert_equal ["cover", false, "Wait"], other.values_at("fit", "grayscale", "loading")
  end

  def test_nested_content_and_failure
    missing, corrupt, valid = nodes do |ui|
      failed = ui.image_content do |panel|
        panel.row(gap: 8) do |row|
          row.text("Unavailable")
          row.button("Retry") {}
        end
      end
      ui.image(MISSING, fallback: failed)
      ui.img(__FILE__, fallback: "Not an image")
      ui.image(PNG, loading: failed)
    end
    assert missing.fetch("failed")
    refute missing.key?("path")
    assert corrupt.fetch("failed")
    assert_equal "Retry", missing.dig("fallback", "children", 0, "children", 1, "label")
    assert_equal "row", valid.dig("loading", "children", 0, "kind")
    assert_raises(ArgumentError) { nodes { |ui| ui.image(MISSING) } }
  end

  def test_registry_contract
    registry = GPUI::ImageRegistry.new.register("rb") { nil }
    assert_raises(ArgumentError) { registry.register("rb") { "a" } }
    assert_raises(ArgumentError) { registry.register("../x") { "b" } }
    assert_raises(ArgumentError) { nodes { |ui| ui.img(__FILE__, registry: registry) } }
    assert nodes { |ui| ui.img(__FILE__, registry: registry, fallback: "No data") }.first.fetch("failed")
    assert_raises(ArgumentError) { nodes { |ui| ui.img("https://invalid/image.rb", registry: registry, fallback: "No") } }
    assert_raises(ArgumentError) { nodes { |ui| ui.image_content { |_| } } }
    assert_raises(ArgumentError) { GPUI::ImageStyle.new(fit: :unknown) }
    broken = GPUI::ImageRegistry.new.register("rb") { raise "loader failed" }
    assert_raises(RuntimeError) { nodes { |ui| ui.img(__FILE__, registry: broken, fallback: "No") } }
  end
end
