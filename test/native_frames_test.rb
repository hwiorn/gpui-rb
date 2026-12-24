# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeFramesTest < Minitest::Test
  # allium:GPUI/MotionLayout
  def test_eased_native_progress_builds_an_ephemeral_typed_subtree
    samples = []
    retained = nil
    renderer = lambda do |frame|
      samples << [frame.segment, frame.progress, frame.position]
      retained = frame
      frame.row(gap: 5) do |row|
        row.text(format("Progress %.0f%%", row.progress * 100), size: 16, weight: :bold)
        row.canvas(width: 100, height: 10) { |pen| pen.rect(0, 0, 100 * row.progress, 10, fill: "#224466") }
      end
    end
    session, hook = single(renderer)
    assert_empty samples
    node = JSON.parse(dispatch(session, hook, 0, 0.25))
    assert_equal [[0, 0.25, 0.25]], samples
    row = node.fetch("children").first
    assert_equal ["row", 5], row.values_at("kind", "gap")
    assert_equal "Progress 25%", row.dig("children", 0, "content")
    assert_equal 25.0, row.dig("children", 1, "shapes", 0, "width")
    assert_raises(RuntimeError) { retained.button("Too late") {} }
    assert_raises(RuntimeError) { retained.text("Too late") }
    assert_includes dispatch(session, hook, 0, 0.75), "Progress 75%"
  end

  def test_sequence_and_spring_report_local_and_global_phase_without_clipping
    seen = []
    draw = ->(frame) { seen << [frame.segment, frame.progress, frame.position]; frame.text("Tick") }
    timing = GPUI::Animation.new(duration_ms: 120)
    session = GPUI::Session.new do |ui|
      ui.with_animations(key: "chain", animations: [timing, timing.repeat], render_frame: draw)
      ui.with_spring(key: "spring", target: 1, render_frame: draw)
    end
    sequence, spring = JSON.parse(session.snapshot).fetch("children")
    assert_equal [{}, {}, {}], sequence.fetch("frames")
    assert_equal [{}, {}], spring.fetch("frames")
    dispatch(session, sequence.fetch("render_frame"), 1, 0.75)
    dispatch(session, spring.fetch("render_frame"), 0, 1.125)
    assert_equal [[1, 0.75, 1.75], [0, 1.125, 1.125]], seen
    assert_raises(ArgumentError) { dispatch(session, spring.fetch("render_frame"), 1, 0.0) }
    assert_raises(ArgumentError) { dispatch(session, spring.fetch("render_frame"), 0, Float::NAN) }
  end

  def test_render_lifetime_and_subscription_guards
    label = GPUI.state("One")
    calls = 0
    session, hook = single(->(frame) { calls += 1; frame.text(label.value) })
    session.start
    assert_includes dispatch(session, hook, 0, 0.5), "One"
    label.value = "Two"
    assert session.busy?
    fresh = JSON.parse(session.snapshot).dig("children", 0, "render_frame")
    assert_nil dispatch(session, hook, 0, 0.5)
    assert_includes dispatch(session, fresh, 0, 0.5), "Two"
    session.close
    assert_nil dispatch(session, fresh, 0, 0.5)
    assert_equal 2, calls
  ensure
    session&.close
  end

  def test_state_writes_recursion_and_excessive_or_unsupported_content_are_rejected
    value = GPUI.state(3)
    session, hook = single(->(_frame) { value.value = 5 })
    assert_raises(RuntimeError) { dispatch(session, hook, 0, 0.25) }
    assert_equal 3, value.value
    session, hook = single(->(_frame) { dispatch(session, hook, 0, 0.25) })
    assert_raises(RuntimeError) { dispatch(session, hook, 0, 0.25) }
    session, hook = single(->(frame) { frame.input("Invalid") {} })
    assert_raises(NoMethodError) { dispatch(session, hook, 0, 0.25) }
    session, hook = single(->(frame) { 65.times { frame.text("No") } })
    assert_raises(RangeError) { dispatch(session, hook, 0, 0.25) }
    session, hook = single(->(frame) { 32.times { frame.text("x" * 4096) } })
    assert_raises(RangeError) { dispatch(session, hook, 0, 0.25) }
    stack = ->(frame) { frame.column(&stack) }
    session, hook = single(stack)
    assert_raises(RangeError) { dispatch(session, hook, 0, 0.25) }
    session, hook = single(->(_frame) {})
    assert_nil dispatch(session, hook, 0, 0.0)
    session, hook = single(->(frame) { frame.column {} })
    assert_raises(ArgumentError) { dispatch(session, hook, 0, 0.0) }
  end

  def test_existing_static_children_and_mapped_styles_remain_valid
    timing = GPUI::Animation.new(duration_ms: 150)
    from = GPUI.style(width: 10)
    to = GPUI.style(width: 100)
    render = ->(frame) { frame.text("Current") }
    session = GPUI::Session.new do |ui|
      ui.with_animation(key: "old", animation: timing, from:, to:) { |box| box.text("Ordinary") }
      ui.with_animation(key: "both", animation: timing, from:, to:, render_frame: render) { |box| box.text("Prefix") }
    end
    old, both = JSON.parse(session.snapshot).fetch("children")
    refute old.key?("render_frame")
    assert_equal "Ordinary", old.dig("child", "children", 0, "content")
    assert_equal "Prefix", both.dig("child", "children", 0, "content")
    assert_includes dispatch(session, both.fetch("render_frame"), 0, 0.5), "Current"
    GPUI.build do |ui|
      assert_raises(TypeError) { ui.with_animation(key: "x", animation: timing, render_frame: "no") {} }
      assert_raises(ArgumentError) { ui.with_animation(key: "x", animation: timing) {} }
      assert_raises(ArgumentError) { ui.with_animation(key: "x", animation: timing, from:, render_frame: render) }
      assert_raises(ArgumentError) { ui.with_animations(key: "x", animations: [timing]) {} }
      assert_raises(ArgumentError) { ui.with_spring(key: "x", target: 2, render_frame: render) }
    end
  end

  private

  def single(render)
    timing = GPUI::Animation.new(duration_ms: 500)
    session = GPUI::Session.new do |ui|
      ui.with_animation(key: "meter", animation: timing, render_frame: render)
    end
    [session, JSON.parse(session.snapshot).dig("children", 0, "render_frame")]
  end

  def dispatch(session, hook, segment, progress)
    session.motion_frame(hook.fetch("hook"), hook.fetch("generation"), segment, progress)
  end
end
