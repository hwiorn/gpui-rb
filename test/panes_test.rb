# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class PanesTest < Minitest::Test
  def test_scroll_directions
    session = GPUI::Session.new do |ui|
      ui.scroll(height: 80) {}
      ui.scroll(height: 80, axis: :horizontal, width: 200) {}
      ui.scroll(height: 80, axis: :both) {}
    end
    vertical, horizontal, both = JSON.parse(session.snapshot).fetch("children")
    refute vertical.key?("axis")
    assert_equal "horizontal", horizontal.fetch("axis")
    assert_equal 200, horizontal.dig("style", "width")
    assert_equal "both", both.fetch("axis")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.scroll(height: 20, axis: :x) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.scroll(height: 20, width: 0) {} } }
  end

  def pane(state, axis: :horizontal)
    GPUI::Session.new do |ui|
      ui.split(state, axis:, width: 300, height: 200, min_pane: 60) do |split|
        split.text("Before")
        split.text("After")
      end
    end
  end

  def test_bounds_and_routes
    windows = GPUI.instance_variable_get(:@windows)
    first, second = GPUI.state(140), GPUI.state(80)
    left, right = pane(first), pane(second, axis: :vertical)
    GPUI.instance_variable_set(:@windows, { 100 => left, 101 => right })
    id = JSON.parse(left.snapshot).dig("children", 0, "id")
    other = JSON.parse(right.snapshot).dig("children", 0, "id")
    GPUI.send(:dispatch_resize, 100, id, -1)
    assert_equal 60, first.value
    assert_equal 80, second.value
    GPUI.send(:dispatch_resize, 101, other, 500)
    assert_equal 134, second.value
    version = second.version
    GPUI.send(:dispatch_resize, 101, other, 500)
    assert_equal version, second.version
    GPUI.send(:dispatch_resize, 100, other, 125)
    assert_equal 60, first.value
  ensure
    GPUI.instance_variable_set(:@windows, windows)
  end

  def test_replacing_axis_invalidates_in_flight_resize
    state = GPUI.state(100)
    axis = :horizontal
    session = GPUI::Session.new do |ui|
      ui.split(state, axis:) { |bar| bar.text("First"); bar.text("Last") }
    end
    id = JSON.parse(session.snapshot).dig("children", 0, "id")
    session.resize_split(id, 140)
    assert_equal id, JSON.parse(session.snapshot).dig("children", 0, "id")
    axis = :vertical
    updated = JSON.parse(session.snapshot).dig("children", 0, "id")
    session.resize_split(id, 170)
    assert_equal 140, state.value
    session.resize_split(updated, 150)
    assert_equal 150, state.value
  end

  def test_bad_children_and_sizes
    state = GPUI.state(120)
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.split(state) { |s| s.text("alone") } } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.split(state, width: 100, min_pane: 50) {} } }
    assert_raises(TypeError) { pane(GPUI.state("not numeric")).snapshot }
  end
end
