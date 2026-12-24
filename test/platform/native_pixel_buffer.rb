# frozen_string_literal: true
# allium:GPUI/ScopeMedia

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativePixelBufferPlatformTest < Minitest::Test
  MARK = '<svg viewBox="0 0 12 12"><circle cx="6" cy="6" r="4"/></svg>'

  def test_native_surfaces_can_be_used_in_passive_appearances_and_tooltips
    raw = GPUI::PixelBuffer.new(width: 4, height: 2, nv12: "\x80".b * 12)
    raw.with_native do |buffer|
      face = ->(body) { body.surface(buffer, size: [60, 40]) }
      frames = draw do |ui|
        ui.container_query(width: 128, height: 96) do |container|
          container.uniform_list(count: 1, height: 80, row_height: 64) do |row, _|
            row.button("Video", appearance: face) {}
          end
        end
      end
      assert_operator frames.first.fetch("color_sprites"), :>=, 1
      tip = GPUI.tooltip(description: "Video frame", &face)
      hinted = GPUI::Session.new { |ui| ui.button("Preview", tooltip: tip) {} }
      GPUI.send(:native_validate, hinted.snapshot)
    ensure
      hinted&.close
    end
  end

  def test_measured_viewport_reuses_the_current_native_frame
    raw = GPUI::PixelBuffer.new(width: 4, height: 2, nv12: "\x80".b * 12)
    raw.with_native do |buffer|
      frames = draw do |ui|
        ui.container_query(width: 128, height: 96) do |container|
          container.surface(buffer, size: [96, 48])
        end
      end
      assert_operator frames.first.fetch("color_sprites"), :>=, 1
    end
  end

  def test_retained_pixels_are_shared_without_materializing_another_encoded_payload
    raw = GPUI::PixelBuffer.new(width: 256, height: 128, nv12: "\x80".b * (256 * 128 * 3 / 2))
    raw.with_native do |buffer|
      frames = draw do |ui|
        ui.surface(buffer, size: [192, 60])
        ui.surface(buffer, fit: :cover, size: [160, 64])
      end
      assert_operator frames.first.fetch("color_sprites"), :>=, 2
      session = GPUI::Session.new do |ui|
        ui.surface(buffer)
        ui.surface(buffer, fit: :none)
      end
      first = session.snapshot
      refute_includes first, "nv12"
      assert_operator first.bytesize, :<, 4096
      tokens = JSON.parse(first).fetch("children").map { |item| item.fetch("native_buffer") }
      assert_equal 1, tokens.uniq.length
      assert_equal tokens.first, JSON.parse(session.snapshot).dig("children", 0, "native_buffer")
      raw.with_native do |other|
        nested = GPUI::Session.new { |ui| ui.surface(other) }
        refute_equal tokens.first, JSON.parse(nested.snapshot).dig("children", 0, "native_buffer")
        GPUI.send(:native_validate, first)
      ensure
        nested&.close
      end
      GPUI.send(:native_validate, first)
    ensure
      session&.close
    end
  end

  def test_failed_scope_retires_ruby_and_native_tokens_and_never_allows_cross_thread_access
    raw = GPUI::PixelBuffer.new(width: 2, height: 2, nv12: "\x88".b * 6)
    snapshot = stale = nil
    failure = RuntimeError.new("drawing failed")
    raised = assert_raises(RuntimeError) do
      raw.with_native do |buffer|
        stale = buffer.dup
        session = GPUI::Session.new { |ui| ui.surface(buffer) }
        snapshot = session.snapshot
        GPUI.send(:native_validate, snapshot)
        other = Thread.new do
          assert_raises(ThreadError) { GPUI.build { |ui| ui.surface(buffer) } }
          assert_raises(ArgumentError) { GPUI.send(:native_validate, snapshot) }
        end
        other.value
        raise failure
      ensure
        session&.close
      end
    end
    assert_same failure, raised
    assert_predicate stale, :closed?
    assert_raises(IOError) { GPUI.build { |ui| ui.surface(stale) } }
    assert_raises(ArgumentError) { GPUI.send(:native_validate, snapshot) }
    raw.with_native do |valid|
      refute_predicate valid, :closed?
      assert_raises(ArgumentError) { GPUI.send(:native_validate, snapshot) }
    end
  end

  def test_live_svg_channels_receive_native_progress_and_render_with_a_pixel_buffer
    calls = Hash.new { |h, name| h[name] = [] }
    curve = ->(name) { ->(t) { calls[name] << t; t * t } }
    frames = draw do |ui|
      ui.svg_data(MARK, duration_ms: 600, scale: [2, 2], translate: [4, 6], rotation: 45, alpha: 0.4,
                  easing: curve.call(:all), max_fps: 30)
      ui.svg_data(MARK, duration_ms: 600, scale: [2, 2], translate: [4, 6], rotation: 45, alpha: 0.4,
                  scale_easing: curve.call(:scale), translation_easing: curve.call(:translate),
                  rotation_easing: curve.call(:turn), alpha_easing: curve.call(:alpha))
      ui.svg_data(MARK, spin: true, duration_ms: 750, rotation_easing: curve.call(:spin))
      ui.surface(GPUI::PixelBuffer.from_planes(width: 2, height: 2, luma: "ab_cd_", chroma: "uv", luma_stride: 3))
    end
    refute_empty frames
    assert_equal %i[all alpha scale spin translate turn], calls.keys.sort
    calls.each_value do |samples|
      assert samples.all? { |value| value.is_a?(Float) && value.between?(0.0, 1.0) }
    end
  end

  def test_live_svg_failure_does_not_silently_fall_back_to_a_preset
    failure = RuntimeError.new("invalid timing function")
    error = assert_raises(RuntimeError) do
      draw do |ui|
        ui.svg_data(MARK, spin: true, duration_ms: 750, rotation_easing: ->(_t) { raise failure })
      end
    end
    assert_same failure, error
  end

  private

  def draw(&block)
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) do |frames|
      scenes.concat(JSON.parse(test_draw_windows(frames, false)))
    end
    GPUI.run(&block)
    scenes
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
