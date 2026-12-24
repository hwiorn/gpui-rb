# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class PixelSurfaceTest < Minitest::Test
  # allium:GPUI/ElementAudit
  def test_surface_owns_the_exact_interleaved_bytes
    pixels = [0, 63, 127, 255, 120, 137].pack("C*")
    node = GPUI.build { |ui| ui.surface(width: 2, height: 2, nv12: pixels) }.children.fetch(0)
    pixels.clear
    assert_instance_of GPUI::PixelSurface, node
    assert_predicate node.nv12, :frozen?
    assert_equal [2, 2, "003f7fff7889"], [node.width, node.height, node.nv12.unpack1("H*")]

    session = GPUI::Session.new do |ui|
      ui.surface(width: 2, height: 2, nv12: node.nv12)
    end
    assert_equal({ "kind" => "surface", "width" => 2, "height" => 2, "nv12" => "003f7fff7889" },
                 JSON.parse(session.snapshot).dig("children", 0))
  end

  def test_validates_geometry_and_byte_size_before_adding_a_child
    tree = GPUI.build do |ui|
      [0, -2, 3, 1026, 1 << 70].each do |dimension|
        assert_raises(ArgumentError) { ui.surface(width: dimension, height: 2, nv12: "x" * 6) }
        assert_raises(ArgumentError) { ui.surface(width: 2, height: dimension, nv12: "x" * 6) }
      end
      assert_raises(TypeError) { ui.surface(width: 2.0, height: 2, nv12: "x" * 6) }
      assert_raises(TypeError) { ui.surface(width: 2, height: nil, nv12: "x" * 6) }
      assert_raises(TypeError) { ui.surface(width: 2, height: 2, nv12: [0] * 6) }
      ["x" * 5, "x" * 7, "é" * 6].each do |invalid|
        assert_raises(ArgumentError) { ui.surface(width: 2, height: 2, nv12: invalid) }
      end
      ui.surface(width: 1024, height: 2, nv12: "é" * 1536)
    end
    assert_equal 1, tree.children.size
    assert_equal Encoding::BINARY, tree.children.fetch(0).nv12.encoding
  end

  def test_color_bars_preserve_luma_when_muting_color
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/pixel_surface.rb", __dir__))
    color = JSON.parse(driver.snapshot).fetch("children").find { |child| child.fetch("kind") == "surface" }
    luma_size = color.fetch("width") * color.fetch("height")
    original = [color.fetch("nv12")].pack("H*")
    assert_equal luma_size * 3 / 2, original.bytesize
    assert_operator original.byteslice(0, luma_size).bytes.uniq.length, :>=, 6
    driver.press("Mute color")
    muted = JSON.parse(driver.snapshot).fetch("children").find { |child| child.fetch("kind") == "surface" }
    mono = [muted.fetch("nv12")].pack("H*")
    assert_equal original.byteslice(0, luma_size), mono.byteslice(0, luma_size)
    assert_equal [128], mono.byteslice(luma_size..).bytes.uniq
    refute_equal mono, original
    driver.press("Restore color")
    assert_includes JSON.parse(driver.snapshot).fetch("children"), color
  ensure
    driver&.close
  end
end
