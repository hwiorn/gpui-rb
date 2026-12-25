# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

class SliderTest < Minitest::Test
  def slider(value, **options, &changed)
    GPUI.build do |ui|
      ui.slider("Volume", value, min: 0, max: 10, width: 112, step: 4, **options, &changed)
    end.children.fetch(0)
  end

  # allium:GPUI/Slider
  def test_pointer_selects_nearest_stop_and_only_reports_changed_values
    value = GPUI.state(0)
    changes = []
    title, surface = slider(value) { |n| changes << [n, value.value] }.children
    assert_equal "Volume: 0", title.content
    assert_equal 112, surface.child.children.first.width
    point = ->(x, button) { GPUI::PointerEvent.new(:move, x, 8, 0.0, 0.0, button, false, false, false, false) }
    surface.handlers.fetch(:press).call(point.call(40, :right))
    surface.handlers.fetch(:move).call(point.call(95, nil))
    assert_empty changes
    surface.handlers.fetch(:press).call(point.call(40, :left))
    [40, 80, 110, 120, -10].each { |x| surface.handlers.fetch(:move).call(point.call(x, :left)) }
    assert_equal [[4, 4], [8, 8], [10, 10], [0, 0]], changes
  end

  def test_keys_and_partial_last_step
    value = GPUI.state(10)
    changes = []
    handler = slider(value) { |n| changes << n }.children.last.handlers.fetch(:key_down)
    %w[right left down up home home end right x].each do |key|
      handler.call(GPUI::KeyEvent.new(:key_down, key, false, false, false, false, false))
    end
    assert_equal [8, 4, 8, 0, 10], changes
  end

  def test_signed_range_and_accent
    value = GPUI.state(-10)
    surface = slider(value, min: -10, max: 10, step: 5, accent: "#00AA88").children.last
    thumb = surface.child.children.first.shapes.last
    assert_equal 0x00AA88, thumb.fetch(:color)
    assert_equal :circle, thumb.fetch(:kind)
    surface.handlers.fetch(:press).call(GPUI::PointerEvent.new(:press, 56, 9, 0, 0, :left, false, false, false, false))
    assert_equal 0, value.value
  end

  # allium:GPUI/DecimalSlider
  def test_decimal_steps_are_exact
    seen = []
    value = GPUI.state(0.0)
    title, surface = slider(value, max: 1, step: 0.1) { |now| seen << now }.children
    key = ->(name) { surface.handlers.fetch(:key_down).call(GPUI::KeyEvent.new(:key_down, name, false, false, false, false, false)) }
    assert_equal "Volume: 0.0", title.content
    10.times { key.call("right") }
    assert_equal [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0], seen
    3.times { key.call("left") }
    assert_equal 0.7, value.value
    # Width 112 leaves 100 pixels of track after a radius of 6.
    surface.handlers.fetch(:press).call(GPUI::PointerEvent.new(:press, 6 + 34, 8, 0.0, 0.0, :left, false, false, false, false))
    assert_equal 0.3, value.value
    key.call("end")
    assert_equal 1.0, value.value
    assert_kind_of Float, value.value
  end

  # allium:GPUI/DecimalSlider
  def test_decimal_bounds_and_short_last_step
    value = GPUI.state(-0.5)
    _, surface = slider(value, min: -0.5, max: 0.5, step: 0.3).children
    key = ->(name) { surface.handlers.fetch(:key_down).call(GPUI::KeyEvent.new(:key_down, name, false, false, false, false, false)) }
    found = 4.times.map { key.call("right"); value.value }
    assert_equal [-0.2, 0.1, 0.4, 0.5], found
    key.call("left")
    assert_equal 0.4, value.value
    [{ step: 0.0 }, { step: Float::NAN }, { max: Float::INFINITY }].each { |bad| assert_raises(ArgumentError) { slider(GPUI.state(0.5), **bad) } }
  end

  def test_invalid_inputs_do_not_append
    value = GPUI.state(0)
    tree = GPUI.build do |ui|
      [{ min: 2, max: 2 }, { min: 4, max: 3 }, { min: 1, max: 3 },
       { min: 0, max: 3, step: 0 }, { min: 0, max: 3, width: 12 },
       { min: 0, max: 3, width: 65_536 }, { min: 0, max: 3, accent: "green" }].each do |opts|
        assert_raises(ArgumentError) { ui.slider("N", value, **opts) }
      end
      assert_raises(ArgumentError) { ui.slider(" ", value, min: 0, max: 2) }
      assert_raises(TypeError) { ui.slider("N", value, min: 0, max: 2, step: 0.5) }
      assert_raises(TypeError) { ui.slider("N", value, min: 0, max: 2, disabled: 1) }
      assert_raises(TypeError) { ui.slider("N", GPUI.state("0"), min: 0, max: 2) }
    end
    assert_empty tree.children
  end

  def test_disabled_control_is_not_interactive
    title, canvas = slider(GPUI.state(4), disabled: true) { flunk }.children
    assert_equal "Volume: 4", title.content
    assert_instance_of GPUI::Canvas, canvas
  end

  def test_pointer_snaps_to_nearest_stop_for_short_intervals_and_negative_limits
    [[-5, 6, 4], [-7, -2, 10], [90, 103, 3]].each do |min, max, step|
      value = GPUI.state(min)
      surface = slider(value, min:, max:, step:).children.last
      stops = (min...max).step(step).to_a << max
      (0..100).each do |pixel|
        event = GPUI::PointerEvent.new(:press, pixel + 6, 8, 0, 0, :left, false, false, false, false)
        surface.handlers.fetch(:press).call(event)
        nearest = stops.reverse.min_by { |n| ((n - min) * 100 - pixel * (max - min)).abs }
        assert_equal nearest, value.value
      end
    end
  end
end
