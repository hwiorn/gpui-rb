# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeMotionTest < Minitest::Test
  # allium:GPUI/MotionLayout
  def test_immutable_timing_and_bounded_custom_samples
    calls = []
    curve = GPUI::Animation.sample(count: 5) { |t| calls << t; t * t }
    assert_equal [0.0, 0.25, 0.5, 0.75, 1.0], calls
    assert_equal [0, 0.0625, 0.25, 0.5625, 1], curve
    assert_predicate curve, :frozen?
    base = GPUI::Animation.new(duration_ms: 400)
    copy = curve.dup
    tween = base.repeat_synced.with_easing(copy).with_max_fps(29.97)
    copy.clear
    assert_equal [:once, :linear, nil, nil], [base.playback, base.easing, base.steps, base.max_fps]
    assert_equal [:synced, curve, 29.97], [tween.playback, tween.easing, tween.max_fps]
    assert_predicate tween.easing, :frozen?
    assert_equal :repeat, base.repeat.playback
    assert_equal 12, base.with_steps(12).steps
    assert_raises(ArgumentError) { base.with_steps(0) }
    assert_raises(ArgumentError) { tween.with_steps(4) }
    assert_raises(ArgumentError) { base.with_easing([0, Float::NAN]) }
    assert_equal 5, calls.length
  end

  def test_all_style_tracks_and_presets_reach_the_wire_without_mutable_arrays
    a = GPUI.style(left: -8, top: -4, width: 24, height: 20, opacity: 0.25, radius: 6,
                   padding: 3, padding_x: 4, padding_y: 5, border: "#ffffff", border_width: 1,
                   background: "#102030", color: "#eeeeee")
    b = GPUI.style(left: 8, top: 4, width: 48, height: 40, opacity: 0.75, radius: 12,
                   padding: 6, padding_x: 8, padding_y: 10, border: "#eeeeee", border_width: 2,
                   background: "#6090c0", color: "#ffffff")
    presets = %i[linear quadratic ease_in_out ease_out_quint heartbeat bounce pulsating]
    timings = presets.map { |easing| GPUI::Animation.new(duration_ms: 200, easing:) }
    path = [a, b] * 4
    session = GPUI::Session.new do |ui|
      ui.with_animations(key: "styles", animations: timings, frames: path) do
        path.clear
        timings.clear
      end
    end
    node = JSON.parse(session.snapshot).fetch("children").first
    assert_equal presets.map(&:to_s), node.dig("plan", "animations").map { |timing| timing.fetch("easing") }
    assert_equal 8, node.fetch("frames").length
    assert_equal 13, node.fetch("frames").first.size
    assert_equal 0x6090c0, node.dig("frames", 1, "background")
    assert_equal 0xffffff, node.dig("frames", 1, "color")
  end

  def test_single_and_chained_animations_wrap_real_children_and_preserve_keys
    fade = GPUI::Animation.new(duration_ms: 240, easing: :quadratic)
    path = frames
    clicks = 0
    session = GPUI::Session.new do |ui|
      ui.with_animation(key: "action", animation: fade.with_steps(6), from: path[0], to: path[1],
                        map_element: GPUI.style(padding: 6, border: "#112233")) do |body|
        body.button("Click") { clicks += 1 }
      end
      ui.with_animations(key: "banner", animations: [fade, fade.repeat_synced.with_easing([0, 1.25, 0])],
                         frames: path) { |body| body.text("Ready") }
    end
    first, second = JSON.parse(session.snapshot).fetch("children")
    assert_equal ["transition", "mapped", "action", "single"], [*first.values_at("kind", "effect", "key"), first.dig("plan", "kind")]
    assert_equal({ "duration_ms" => 240, "easing" => "quadratic", "playback" => "once", "steps" => 6 },
                 first.dig("plan", "animation"))
    assert_equal({ "padding" => 6, "border" => 0x112233 }, first.fetch("map_element"))
    assert_equal "Click", first.dig("child", "children", 0, "label")
    assert_equal "sequence", second.dig("plan", "kind")
    assert_equal [0, 1.25, 0], second.dig("plan", "animations", 1, "easing")
    assert_equal "synced", second.dig("plan", "animations", 1, "playback")
    assert_equal [0x112233, 0xaabbcc, 0x778899], second.fetch("frames").map { |frame| frame.fetch("background") }
    assert_equal [-8, 32, 8], second.fetch("frames").map { |frame| frame.fetch("left") }
    session.update(first.dig("child", "children", 0, "id"))
    assert_equal 1, clicks
    assert_empty JSON.parse(session.update(nil)).fetch("patch")
  end

  def test_general_spring_retargets_and_accepts_all_native_playback_states
    target = 0.5
    playback = :running
    path = frames
    session = GPUI::Session.new do |ui|
      ui.with_spring(key: "card", target:, frames: path, initial: 0, stiffness: 130, damping: 18, mass: 1.5,
                     epsilon: 0.01, playback:, map_element: GPUI.style(radius: 8)) { |box| box.text("Card") }
    end
    first = JSON.parse(session.snapshot).fetch("children").first
    assert_equal ["spring", 0.5, 0, 130, 18, 1.5, 0.01, "running"],
                 first.fetch("plan").values_at("kind", "target", "initial", "stiffness", "damping", "mass", "epsilon", "playback")
    assert_equal 8, first.dig("map_element", "radius")
    target = 2
    %i[paused stopped completed cancelled running].each do |state|
      playback = state
      index, node = JSON.parse(session.update(nil)).fetch("patch").fetch(0)
      assert_equal [0, "card", 2, state.to_s], [index, node["key"], node.dig("plan", "target"), node.dig("plan", "playback")]
    end
  end

  def test_bad_timing_never_samples_unbounded_blocks
    [0, -1, 60_001, 2.5].each { |bad| assert_raises(ArgumentError) { GPUI::Animation.new(duration_ms: bad) } }
    [{ playback: :unknown }, { steps: 0 }, { steps: 4097 }, { steps: 2.0 }, { max_fps: 241 },
     { max_fps: Float::NAN }, { max_fps: 60, steps: 4 }, { easing: :unsafe }, { easing: proc {} },
     { easing: [0, "bad"] }, { easing: [0, Float::INFINITY] }, { easing: [0, 5] },
     { easing: [0] }, { easing: [0] * 258 }].each do |bad|
      assert_raises(ArgumentError) { GPUI::Animation.new(duration_ms: 100, **bad) }
    end
    [1, 258, 1.5].each { |count| assert_raises(ArgumentError) { GPUI::Animation.sample(count:) { flunk } } }
    assert_raises(ArgumentError) { GPUI::Animation.sample { Float::NAN } }
    assert_raises(ArgumentError) { GPUI::Animation.sample }
  end

  def test_bad_mappings_and_unreachable_chains_are_rejected_before_layout
    fade = GPUI::Animation.new(duration_ms: 250)
    path = frames
    tree = GPUI.build do |ui|
      [[], [path[0]], [path[0]] * 34, [path[0], GPUI.style(width: 5)],
       [GPUI.style, GPUI.style], [GPUI.style(font: "Arial")] * 2].each do |bad|
        assert_raises(ArgumentError) { ui.with_spring(key: "x", target: 0, frames: bad) { flunk } }
      end
      [{ target: 3 }, { initial: -1 }, { stiffness: 0 }, { damping: 0 }, { mass: 0 }, { epsilon: 0 },
       { playback: :unknown }, { target: Float::INFINITY }, { key: "" }].each do |bad|
        assert_raises(ArgumentError) { ui.with_spring(key: "x", target: 0, frames: path, **bad) { flunk } }
      end
      [[], [fade], [fade.repeat, fade], [fade.repeat_synced, fade], [fade] * 33].each do |bad|
        assert_raises(ArgumentError) { ui.with_animations(key: "x", animations: bad, frames: path) { flunk } }
      end
      assert_raises(TypeError) { ui.with_animation(key: "x", animation: 1, from: path[0], to: path[1]) { flunk } }
      assert_raises(TypeError) { ui.with_spring(key: "x", target: 0, frames: [false, path[1]]) { flunk } }
      assert_raises(TypeError) { ui.with_spring(key: "x", target: 0, frames: path, map_element: -> {}) { flunk } }
    end
    assert_empty tree.children
    assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        ui.with_spring(key: "dup", target: 0, frames: path) {}
        ui.spring(key: "dup", target: 1) {}
      end.snapshot
    end
  end

  def test_mapped_visual_content_stays_subject_to_face_validation
    path = frames
    assert_raises(ArgumentError) do
      GPUI.build do |ui|
        ui.button("Bad", appearance: ->(face) do
          face.with_spring(key: "dup", target: 0, frames: path) { |inside| inside.button("Nested") {} }
        end) {}
      end
    end
    node = GPUI.build do |ui|
      ui.button("Good", appearance: ->(face) do
        face.with_spring(key: "ok", target: 0, frames: path) { |inside| inside.text("Label") }
      end) {}
    end.children.first
    assert_instance_of GPUI::Motion, node.appearance.children.first
  end

  def test_native_motion_example_redirects_and_pauses_the_spring
    ui = GPUI::Testing::Driver.load(File.expand_path("../examples/native_motion.rb", __dir__))
    assert ui.text?("Target 1 of 3")
    ui.press("Redirect")
    assert ui.text?("Target 2 of 3")
    ui.press("Pause")
    assert ui.text?("Resume")
    assert_includes ui.snapshot, '"playback":"paused"'
    ui.press("Resume")
    assert_includes ui.snapshot, '"playback":"running"'
    ui.press("Redirect")
    ui.press("Redirect")
    assert ui.text?("Target 1 of 3")
  ensure
    ui&.close
  end

  private

  def frames
    [GPUI.style(left: -8, opacity: 0.1, background: "#112233"),
     GPUI.style(left: 32, opacity: 0.7, background: "#aabbcc"),
     GPUI.style(left: 8, opacity: 1, background: "#778899")]
  end
end
