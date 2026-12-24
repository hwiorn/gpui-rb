# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

class NativeBytesTest < Minitest::Test
  FILE = File.expand_path("../examples/gpui/media/ridge-01.png", __dir__)
  PNG = File.binread(FILE).freeze

  def test_owned_bytes_and_text_panel
    input = PNG.dup
    root = GPUI::Session.new do |ui|
      panel = ui.image_status(gap: 3, style: GPUI.style(padding: 6)) do |status|
        status.text("Can't load", weight: :bold)
        status.text("Try again", size: 12)
      end
      ui.image_bytes(input, fit: :cover, grayscale: true, loading: "Loading", fallback: panel)
      ui.image(FILE, loading: panel)
      input.clear
    end
    bytes, file = JSON.parse(root.snapshot).fetch("children")
    assert_equal PNG, [bytes.fetch("bytes")].pack("H*")
    refute bytes.key?("path")
    assert_equal ["cover", true, "Loading"], bytes.values_at("fit", "grayscale", "loading")
    assert_equal file["loading"], bytes["fallback"]
    assert_equal 6, bytes.dig("fallback", "style", "padding")
    assert_equal "bold", bytes.dig("fallback", "children", 0, "weight")
    assert_equal "Try again", bytes.dig("fallback", "children", 1, "content")
    assert_kind_of Integer, bytes["id"]
  end

  def test_animation_has_unique_ids_and_immutable_data
    gif = File.binread(File.join(File.dirname(FILE), "daylight.gif"))
    frames = JSON.parse(GPUI::Session.new do |ui|
      2.times { assert ui.image_bytes(gif).bytes.frozen? }
    end.snapshot).fetch("children")
    assert_equal 2, frames.map { |image| image.fetch("id") }.uniq.length
  end

  def test_rejects_implicit_resources_and_invalid_status
    GPUI.build do |ui|
      [FILE, "https://example.org/test.jpg", "data:image/png;base64,iVBOR", "", PNG + "x" * 4_194_304].each do |bytes|
        assert_raises(ArgumentError) { ui.image_bytes(bytes) }
      end
      assert_raises(TypeError) { ui.image_bytes([]) }
      assert_raises(ArgumentError) { ui.image_bytes(PNG, fit: :wide) }
      assert_raises(ArgumentError) { ui.image_bytes(PNG, grayscale: :yes) }
      assert_raises(ArgumentError) { ui.image_status { |_| } }
      assert_raises(ArgumentError) { ui.image_status { |s| s.button("Retry") {} } }
      assert_raises(ArgumentError) { ui.image_status { |s| 5.times { s.text("x") } } }
      assert_raises(ArgumentError) { ui.image_status { |s| s.text("x", id: "text") } }
      assert_raises(ArgumentError) { ui.image_status { |s| s.text(" ") } }
      assert_raises(ArgumentError) { ui.image_bytes(PNG, fallback: "x".b << 255) }
    end
  end
end
