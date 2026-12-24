# frozen_string_literal: true
# allium:GPUI/ScopeMedia

require "minitest/autorun"
require "gpui/testing"

class NativePixelBufferTest < Minitest::Test
  MARK = '<svg viewBox="0 0 12 12"><circle cx="6" cy="6" r="4"/></svg>'
  SAIL = File.expand_path("../examples/gpui/media/sail-0.svg", __dir__)

  def test_native_lifetime_requires_a_block_even_before_the_extension_is_loaded
    owned = GPUI::PixelBuffer.new(width: 2, height: 2, nv12: "sample")
    assert_raises(ArgumentError) { owned.with_native }
    refute_respond_to GPUI::NativePixelBuffer, :new
    assert_raises(TypeError) { GPUI.build { |ui| ui.surface(123) } }
  end

  def test_svg_asset_namespace_and_local_file_share_validation_without_implicit_io
    calls = []
    provider = GPUI::ImageProvider.new do |name|
      calls << name
      case name
      when :sail then SAIL
      when :mark then GPUI::ImageAsset.new(bytes: MARK)
      when :script then GPUI::ImageAsset.new(bytes: '<svg viewBox="0 0 1 1"><script/></svg>')
      else raise KeyError, "unknown icon"
      end
    end
    direct, resolved, embedded = GPUI.build do |ui|
      ui.svg(SAIL)
      ui.vector_image(:sail, assets: provider)
      ui.svg(:mark, assets: provider, tint: "#334455")
      assert_raises(ArgumentError) { ui.svg(:script, assets: provider) }
      assert_raises(ArgumentError) { ui.svg("https://example.invalid/icon.svg", assets: provider) }
      assert_raises(KeyError) { ui.svg(:missing, assets: provider) }
      assert_raises(TypeError) { ui.svg(:mark) }
      assert_raises(TypeError) { ui.svg(:mark, assets: {}) }
    end.children
    assert_equal [:sail, :mark, :script, :missing], calls
    assert_equal direct.source, resolved.source
    assert_equal MARK, embedded.source
    assert_equal 0x334455, embedded.tint
  end

  def test_svg_easing_hooks_are_not_serialized_as_objects_or_evaluated_at_build_time
    samples = []
    curve = ->(t) { samples << t; t * t }
    session = GPUI::Session.new do |ui|
      ui.svg_data(MARK, duration_ms: 800, scale: [0.5, 1], rotation: 90, easing: curve,
                  scale_easing: :quadratic, rotation_easing: ->(t) { 1.0 - t })
    end
    frame = session.snapshot
    assert_empty samples
    refute_includes frame, "Proc"
    timing = JSON.parse(frame).dig("children", 0, "transform")
    assert_equal "quadratic", timing["scale_easing"]
    ease = timing.fetch("easing")
    turn = timing.fetch("rotation_easing")
    assert_equal 0.25, session.motion_easing(ease.fetch("hook"), ease.fetch("generation"), 0, 0.5)
    assert_equal 0.75, session.motion_easing(turn.fetch("hook"), turn.fetch("generation"), 0, 0.25)
    session.snapshot
    assert_nil session.motion_easing(ease.fetch("hook"), ease.fetch("generation"), 0, 0.75)
    assert_equal [0.5], samples
  end

  def test_native_svg_presets_are_complete_and_callbacks_are_checked
    GPUI.build do |ui|
      [:linear, :quadratic, :ease_in_out, :ease_out_quint, :heartbeat].each do |preset|
        assert_equal preset, ui.svg_data(MARK, duration_ms: 10, easing: preset).transform.fetch(:easing)
      end
      [-> { 0 }, ->(a, b) { a + b }, :spring, false].each do |bad|
        assert_raises(ArgumentError) { ui.svg_data(MARK, duration_ms: 10, translation_easing: bad) }
      end
      assert_raises(ArgumentError) { ui.svg_data(MARK, alpha_easing: ->(t) { t }) }
    end
  end

  def test_prepared_planes_remove_row_padding_and_own_pixels_across_frames
    luma = "\x00\x3f__\x7f\xff__".b
    chroma = "\x78\x89!".b
    buffer = GPUI::PixelBuffer.from_planes(width: 2, height: 2, luma:, chroma:, luma_stride: 4, chroma_stride: 3)
    luma.clear
    chroma.clear
    assert_equal "003f7fff7889", buffer.nv12.unpack1("H*")
    assert_predicate buffer, :frozen?
    assert_predicate buffer.nv12, :frozen?

    children = GPUI.build do |ui|
      ui.surface(buffer, fit: :cover, size: [9, 6])
      ui.surface(buffer)
    end.children
    assert_same buffer.nv12, children[0].nv12
    assert_same children[0].nv12, children[1].nv12
    assert_equal [:cover, [9, 6]], [children[0].fit, children[0].size]
    assert_equal [:contain, nil], [children[1].fit, children[1].size]
  end

  def test_multirow_chroma_respects_its_own_stride_and_optional_trailing_padding
    buffer = GPUI::PixelBuffer.from_planes(width: 2, height: 4, luma: "12_34_56_78",
      chroma: "ab--cd", luma_stride: 3, chroma_stride: 4)
    session = GPUI::Session.new { |ui| ui.surface(buffer) }
    assert_equal "12345678abcd".unpack1("H*"), JSON.parse(session.snapshot).dig("children", 0, "nv12")
    compact = GPUI::PixelBuffer.from_planes(width: 2, height: 4, luma: "12345678", chroma: "abcd")
    assert_equal buffer.nv12, compact.nv12
  end

  def test_invalid_planes_are_rejected_before_mounting
    planes = { width: 2, height: 4, luma: "12345678", chroma: "abcd" }
    [{ luma_stride: 1 }, { chroma_stride: 3 }, { luma: "123456789" }, { chroma: "abc" },
     { width: 3 }, { height: 0 }, { width: 16_386 }, { width: 8192, height: 8192 }].each do |bad|
      assert_raises(ArgumentError) { GPUI::PixelBuffer.from_planes(**planes.merge(bad)) }
    end
    [{ luma: nil }, { chroma: 4 }, { chroma_stride: 2.0 }, { luma_stride: nil }].each do |bad|
      assert_raises(TypeError) { GPUI::PixelBuffer.from_planes(**planes.merge(bad)) }
    end
    buffer = GPUI::PixelBuffer.from_planes(**planes)
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.surface(buffer, width: 2, height: 4, nv12: buffer.nv12) }
      assert_raises(TypeError) { ui.surface(42) }
    end
  end

  def test_full_hd_and_wide_inputs_are_not_rejected_as_thumbnails
    bytes = "\x80".b * (1920 * 1080 * 3 / 2)
    node = GPUI.build { |ui| ui.surface(width: 1920, height: 1080, nv12: bytes) }.children.fetch(0)
    assert_equal [1920, 1080, bytes.bytesize], [node.width, node.height, node.nv12.bytesize]
    bytes.setbyte(0, 0)
    assert_equal 128, node.nv12.getbyte(0)
  end
end
