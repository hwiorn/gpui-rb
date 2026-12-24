# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeFramesPlatformTest < Minitest::Test
  def test_native_frame_hook_schema
    timing = GPUI::Animation.new(duration_ms: 500)
    session = GPUI::Session.new do |ui|
      ui.with_animation(key: "test", animation: timing, render_frame: ->(frame) { frame.text("Measured") })
    end
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    node = frame.fetch("children").first
    [nil, {}, { "hook" => -1, "generation" => 1 }, { "hook" => 0, "generation" => 0 },
     { "hook" => 0, "generation" => 1, "pointer" => 1 }].each do |bad|
      node["render_frame"] = bad
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  end

  def test_native_layout_provides_each_eased_step_and_draws_passive_children
    samples = Hash.new { |h, key| h[key] = [] }
    render = lambda do |key|
      lambda do |frame|
        samples[key] << [frame.segment, frame.progress, frame.position]
        frame.row do |row|
          row.text(key.to_s, style: GPUI.style(background: "#DBE9FF", width: 64, height: 16))
          row.canvas(width: 80, height: 12) do |pen|
            pen.rect(0, 0, 64 * frame.progress, 8, fill: "#123456")
          end
        end
      end
    end
    single = GPUI::Animation.new(duration_ms: 30_000, easing: [0.25, 0.25])
    pair = GPUI::Animation.new(duration_ms: 30_000, easing: [0.5, 0.5])
    scenes = draw do
      GPUI.run { |ui| 3.times { ui.column {} } }
      GPUI.run do |ui|
        ui.with_animation(key: "single", animation: single, render_frame: render.call(:single))
        ui.with_animations(key: "pair", animations: [pair, single], render_frame: render.call(:pair))
        ui.with_spring(key: "spring", target: 1.75, frames: [GPUI.style(opacity: 1)] * 3,
                       playback: :completed, render_frame: render.call(:spring))
      end
    end
    assert_includes samples[:single], [0, 0.25, 0.25]
    assert_includes samples[:pair], [0, 0.5, 0.5]
    assert_includes samples[:spring], [1, 0.75, 1.75]
    # Each renderer contributes a styled label and a canvas rect. TestPlatform omits glyph sprites.
    assert_equal 6, scenes.last.fetch("quads") - scenes.first.fetch("quads")
  end

  def test_renderer_errors_reach_the_original_ruby_caller
    original = RuntimeError.new("frame failed")
    error = assert_raises(RuntimeError) do
      draw do
        GPUI.run { |ui| ui.with_spring(key: "failure", target: 1, render_frame: ->(_frame) { raise original }) }
      end
    end
    assert_same original, error
  end

  private

  def draw
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) do |frames|
      scenes.concat(JSON.parse(test_draw_windows(frames, false)))
    end
    yield
    scenes
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
