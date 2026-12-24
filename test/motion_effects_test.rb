# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class MotionEffectsTest < Minitest::Test
  ARROW = GPUI::SpriteAsset.new('<svg viewBox="0 0 24 24"><path d="M0 0L8 4L0 8Z"/></svg>')
  STOPS = [[48, "#f97316"], [224, "#22c55e"], [96, "#a855f7"]].map(&:freeze).freeze

  # allium:GPUI/MotionEffects
  def test_repeat_describes_one_cycle_without_per_frame_ruby_callbacks
    renders = 0
    session = GPUI::Session.new do |ui|
      ui.opacity_sequence(key: "once", values: [0, 1], duration_ms: 20) {}
      ui.opacity_sequence(key: "pulse", values: [0.25, 1, 0.25], duration_ms: 450,
                          repeat: true, easing: :ease_in_out) do |child|
        renders += 1
        child.text("Loading")
      end
    end
    once, pulse = JSON.parse(session.snapshot).fetch("children")
    assert_equal [false, "linear"], once.values_at("repeat", "easing")
    assert_equal [true, "ease_in_out", [0.25, 1, 0.25], 450], pulse.values_at("repeat", "easing", "values", "duration_ms")
    assert_equal "Loading", pulse.dig("child", "children", 0, "content")
    assert_equal 1, renders
    assert_empty JSON.parse(session.update(nil)).fetch("patch")
    assert_equal 2, renders
  end

  def test_svg_presets_keep_legacy_defaults
    options = { color: "#abcdef", period_ms: 2000 }
    session = GPUI::Session.new do |ui|
      ui.sprite(ARROW, motion: :rotate, **options)
      ui.sprite(ARROW, motion: :pulse, **options)
      ui.sprite(ARROW, motion: :rotate, easing: :bounce, max_fps: 60, **options)
      ui.sprite(ARROW, motion: :rotate, easing: :ease_in_out, mode: :retained, **options)
      ui.sprite(ARROW, motion: :pulse, easing: :linear, mode: :rerender, **options)
    end
    nodes = JSON.parse(session.snapshot).fetch("children")
    assert_equal %w[linear ease_out_quint bounce ease_in_out linear], nodes.map { |s| s.fetch("easing") }
    assert_equal %w[retained retained retained retained rerender], nodes.map { |s| s.fetch("mode") }
    assert_equal 60, nodes.fetch(2).fetch("max_fps")
  end

  def test_bounce_keeps_identical_period_and_frame_limit_in_both_native_modes
    session = GPUI::Session.new do |ui|
      %i[retained rerender].each do |mode|
        ui.sprite(ARROW, motion: :rotate, color: "#ffffff", period_ms: 2000, max_fps: 30, easing: :bounce, mode:)
      end
    end
    retained, rerender = JSON.parse(session.snapshot).fetch("children")
    assert_equal ["retained", "rerender"], [retained.fetch("mode"), rerender.fetch("mode")]
    assert_equal ["bounce", 2000, 30], retained.values_at("easing", "period_ms", "max_fps")
    assert_equal retained.except("id", "mode"), rerender.except("id", "mode")
  end

  def test_phase_stops_are_immutable_and_share_the_spring_key_namespace
    stops = [[0, +"#f97316"], [220.5, "#22C55E"]]
    phase = GPUI.build { |ui| ui.spring_phase(key: "fill", target: 0.5, stops:) {} }.children.first
    stops.first.last.clear
    stops.last.clear
    stops.clear
    assert_equal [[0, 0xf97316], [220.5, 0x22c55e]], phase.stops
    assert_predicate phase.stops, :frozen?
    assert phase.stops.all?(&:frozen?)
    assert_equal [:phase, 0.5, 14], [phase.property, phase.target, phase.damping]
    assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        ui.spring(key: "fill", target: 10) {}
        ui.spring_phase(key: "fill", target: 0, stops: STOPS) {}
      end.snapshot
    end
  end

  def test_invalid_profiles_never_render_partial_children
    tree = GPUI.build do |ui|
      [0, nil, :yes].each do |repeat|
        assert_raises(TypeError) { ui.opacity_sequence(key: "a", values: [0, 1], duration_ms: 2, repeat:) { flunk } }
      end
      [:bounce, "linear", nil].each do |easing|
        assert_raises(ArgumentError) { ui.opacity_sequence(key: "a", values: [0, 1], duration_ms: 2, easing:) { flunk } }
      end
      [{ easing: :unknown }, { easing: nil }, { easing: "bounce" }].each do |bad|
        assert_raises(ArgumentError) { ui.sprite(ARROW, motion: :rotate, period_ms: 10, color: "#abc123", **bad) }
      end
      [{ key: "" }, { target: -0.1 }, { target: 2.1 }, { target: Float::INFINITY }, { target: Float::NAN },
       { damping: 0 }, { stops: nil }, { stops: [STOPS.first] }, { stops: [STOPS.first] * 34 },
       { stops: [nil, STOPS.last] }, { stops: [[0, "#123"], STOPS.last] }, { stops: [[-1, "#123456"], STOPS.last] },
       { stops: [[Float::NAN, "#123456"], STOPS.last] }, { stops: [[0, "#123456", 1], STOPS.last] }].each do |bad|
        assert_raises(ArgumentError) { ui.spring_phase(key: "fill", target: 0, stops: STOPS, **bad) { flunk } }
      end
    end
    assert_empty tree.children
  end

  def test_animation_port_redirects_the_same_native_phase_across_three_colors
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/animation.rb", __dir__))
    [0, 1, 2, 0].each do |phase|
      panel = JSON.parse(driver.snapshot).dig("children", 0, "children")
      arrow = panel.find { |item| item.fetch("kind") == "sprite" }
      assert_equal ["bounce", "retained", "rotate", 2000], arrow.values_at("easing", "mode", "motion", "period_ms")
      track = panel.find { |item| item.fetch("kind") == "interactive" }
      fill = track.dig("child", "children").find { |item| item["key"] == "progress" }
      assert_equal ["phase", phase, 14.0], fill.values_at("property", "target", "damping")
      assert_equal [[48, 0xf97316], [224, 0x22c55e], [96, 0xa855f7]], fill.fetch("stops")
      driver.pointer(:press, x: 12, y: 8)
    end
  ensure
    driver&.close
  end
end
