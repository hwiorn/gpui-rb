require "minitest/autorun"
require "gpui"

class MotionTest < Minitest::Test
  def test_opt_in_fade_preserves_actions
    clicked = false
    session = GPUI::Session.new do |ui|
      ui.text("plain")
      ui.fade(duration_ms: 180) do |box|
        box.button("Go") { clicked = true }
      end
    end
    plain, fade = JSON.parse(session.snapshot).fetch("children")
    assert_equal "text", plain.fetch("kind")
    assert_equal "fade", fade.fetch("kind")
    assert_equal 180, fade.fetch("duration_ms")
    session.snapshot(fade.fetch("child").fetch("children").first.fetch("id"))
    assert clicked
  end

  def test_validation
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.fade }
      assert_raises(ArgumentError) { ui.fade(duration_ms: 0) {} }
      assert_raises(TypeError) { ui.fade(duration_ms: 1.5) {} }
    end
  end
end

class TweenTest < Minitest::Test
  def setup
    @now = 10.0
    @tasks = GPUI::Tasks.new(clock: -> { @now })
  end

  def test_curves_and_endpoint
    { linear: 0.25, ease_in: 0.0625, ease_out: 0.4375, ease_in_out: 0.125 }.each do |curve, fraction|
      state = GPUI.state(1.0)
      task = @tasks.animate(state, to: 0.0, duration: 1, easing: curve)
      assert_instance_of GPUI::Task, task
      @now += 0.25
      @tasks.poll
      assert_in_delta 1.0 - fraction, state.value
      assert_instance_of Float, state.value
      @now += 1
      @tasks.poll
      assert_equal 0.0, state.value
      refute @tasks.busy?
    end
  end

  def test_replacement_cancellation_and_cleanup
    state = GPUI.state(0)
    first = @tasks.animate(state, to: 7, duration: 2)
    @now += 1
    @tasks.poll
    assert_equal 4, state.value
    second = @tasks.animate(state, to: -4, duration: 1)
    assert first.cancelled?
    @now += 0.5
    @tasks.poll
    assert_equal 0, state.value
    second.cancel
    @now += 1
    @tasks.poll
    refute @tasks.busy?
    assert_equal 0, state.value
    last = @tasks.animate(state, to: 99, duration: 1)
    @tasks.close
    assert last.cancelled?
  end

  def test_validation_and_exact_large_integer
    state = GPUI.state(2**100)
    assert_raises(TypeError) { @tasks.animate(state, to: 1.0, duration: 1) }
    assert_raises(ArgumentError) { @tasks.animate(state, to: 1, duration: 0) }
    assert_raises(ArgumentError) { @tasks.animate(state, to: 1, duration: Float::NAN) }
    assert_raises(ArgumentError) { @tasks.animate(state, to: 1, duration: 1, easing: :bad) }
    assert_raises(ArgumentError) { @tasks.animate(GPUI.state(0.0), to: Float::INFINITY, duration: 1) }
    @tasks.animate(state, to: 2**100 + 4, duration: 1)
    @now += 0.5
    @tasks.poll
    assert_equal 2**100 + 2, state.value
    @now += 0.5
    @tasks.poll
    assert_equal 2**100 + 4, state.value
    assert_instance_of Integer, state.value
  end
end
