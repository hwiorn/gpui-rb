# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeMotionPlatformTest < Minitest::Test
  def frame
    path = [GPUI.style(width: 48, opacity: 0.5, background: "#112233"), GPUI.style(width: 240, opacity: 1, background: "#556677")]
    timing = GPUI::Animation.new(duration_ms: 300)
    JSON.parse(GPUI::Session.new do |ui|
      ui.with_animation(key: "single", animation: timing.with_easing([0, 1.1, 1]), from: path.first, to: path.last) {}
      ui.with_animations(key: "sequence", animations: [timing, timing.repeat_synced], frames: path + [path.first]) {}
      ui.with_spring(key: "spring", frames: path, target: 1, initial: 0) {}
    end.snapshot)
  end

  def test_schema_rechecks_every_mapping_independently_of_ruby
    valid = frame
    GPUI.send(:native_validate, JSON.generate(valid))
    cases = [
      [0, %w[plan animation duration_ms], 0], [0, %w[plan animation easing], [0]], [0, %w[plan animation easing], "other"],
      [0, %w[plan animation easing], [-5, 0]], [0, %w[plan animation easing], [0] * 258],
      [0, %w[plan animation playback], "infinite"], [0, %w[plan animation max_fps], 241],
      [0, %w[plan animation steps], 0], [0, %w[plan animation steps], 4097],
      [0, %w[plan animation], { "duration_ms" => 50, "playback" => "once", "easing" => "linear", "steps" => 2, "max_fps" => 12 }],
      [0, %w[frames], []], [0, %w[frames], [{}, {}]], [0, %w[frames], [{ "left" => 0 }, { "top" => 1 }]],
      [0, %w[frames], [{ "scale" => 1 }] * 2], [0, %w[frames], [{ "background" => 0x1000000 }] * 2],
      [0, %w[frames], [{ "width" => -1 }] * 2], [0, %w[frames], [{ "opacity" => 1.1 }] * 2],
      [1, ["plan", "animations", 0, "playback"], "repeat"], [1, %w[plan animations], []],
      [2, %w[plan stiffness], 0], [2, %w[plan epsilon], 0], [2, %w[plan mass], 0],
      [2, %w[plan playback], "bogus"], [2, %w[plan damping], -1], [2, %w[plan initial], -0.1], [2, %w[plan target], 2]
    ]
    cases.each do |index, path, bad|
      invalid = JSON.parse(JSON.generate(valid))
      invalid.dig("children", index, *path[0...-1])[path.last] = bad
      assert_raises(ArgumentError, "accepted #{index}:#{path.inspect}") { GPUI.send(:native_validate, JSON.generate(invalid)) }
    end
  end

  def test_actual_gpui_scene_draws_each_wrapper_in_memory
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) do |frames|
      scenes.concat(JSON.parse(test_draw_windows(frames, false)))
    end
    path = [GPUI.style(width: 80, background: "#112233"), GPUI.style(width: 240, background: "#556677")]
    animation = GPUI::Animation.new(duration_ms: 800)
    GPUI.run { |ui| 3.times { ui.column(style: GPUI.style(height: 32)) {} } }
    GPUI.run do |ui|
      ui.with_animation(key: "single", animation: animation.repeat.with_steps(8), from: path.first, to: path.last,
                        map_element: GPUI.style(height: 32)) {}
      ui.with_animations(key: "sequence", animations: [animation, animation.repeat_synced], frames: path + [path.first],
                         map_element: GPUI.style(height: 32)) {}
      ui.with_spring(key: "spring", frames: path, target: 1, initial: 0, map_element: GPUI.style(height: 32)) {}
    end
    assert_equal 2, scenes.size
    assert_operator scenes.last.fetch("quads") - scenes.first.fetch("quads"), :>=, 3
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
