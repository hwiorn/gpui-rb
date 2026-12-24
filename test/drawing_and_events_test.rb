# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class DrawingAndEventsTest < Minitest::Test
  def teardown
    @driver&.close
  end

  def shapes(&draw)
    pen = GPUI::Drawing.new(40, 40)
    draw.call(pen)
    pen.finish.shapes
  end

  # allium:GPUI/StrokeShape
  def test_strokes_carry_their_shape
    drawn = shapes do |pen|
      pen.line(0, 0, 9, 9, color: "#112233", cap: :round)
      pen.polyline([[0, 0], [9, 9]], color: "#112233", join: :bevel, miter_limit: 2)
      pen.path(stroke: "#112233", cap: :square, join: :round) { |path| path.move_to(0, 0); path.line_to(9, 9) }
      pen.line(0, 0, 9, 9, color: "#112233")
    end
    assert_equal [{ cap: :round }, { join: :bevel, miter_limit: 2 }, { cap: :square, join: :round }], drawn.first(3).map { |shape| shape.fetch(:line) }
    refute drawn.last.key?(:line)
  end

  # allium:GPUI/FillRule
  def test_fills_carry_their_rule
    square = [[0, 0], [9, 0], [9, 9]]
    drawn = shapes do |pen|
      pen.polygon(square, fill: "#112233", fill_rule: :non_zero)
      pen.path(fill: "#112233", fill_rule: :non_zero) { |path| path.move_to(0, 0); path.line_to(9, 9) }
      pen.gradient_path(from: "#112233", to: "#445566", fill_rule: :even_odd) { |path| path.move_to(0, 0); path.line_to(9, 9) }
      pen.gradient_polygon(square, from: "#112233", to: "#445566", fill_rule: :non_zero)
      pen.polygon(square, fill: "#112233")
    end
    assert_equal [:non_zero, :non_zero, :even_odd, :non_zero, nil], drawn.map { |shape| shape[:fill_rule] }
    refute drawn.last.key?(:fill_rule)
  end

  # allium:GPUI/StrokeShape
  # allium:GPUI/FillRule
  def test_bad_shapes_are_rejected
    line = ->(pen, **options) { pen.line(0, 0, 9, 9, color: "#112233", **options) }
    path = ->(pen, **options) { pen.path(**options) { |shape| shape.move_to(0, 0); shape.line_to(9, 9) } }
    [[line, { cap: :flat }], [line, { cap: "round" }], [path, { stroke: "#112233", join: :sharp }], [path, { stroke: "#112233", miter_limit: 0.5 }], [line, { miter_limit: false }],
     [path, { stroke: "#112233", miter_limit: 101 }], [path, { fill: "#112233", cap: :round }], [path, { fill: "#112233", fill_rule: :all }],
     [path, { stroke: "#112233", fill_rule: :non_zero }]].each do |draw, options|
      assert_raises(ArgumentError, TypeError, options.inspect) { shapes { |pen| draw.call(pen, **options) } }
    end
  end

  # allium:GPUI/ClickDetails
  # allium:GPUI/WheelStage
  def test_driver_reports_details
    seen = []
    note = ->(event) { seen << [event.kind, event.click_count, event.first_mouse, event.stage] }
    @driver = GPUI::Testing::Driver.new { |ui| ui.interactive(on_press: note, on_release: note, on_wheel: note, on_move: note) { |area| area.text("x") } }
    @driver.pointer(:press, x: 1, y: 1).pointer(:press, x: 1, y: 1, click_count: 2, first_mouse: true).pointer(:release, x: 1, y: 1, click_count: 2)
           .pointer(:move, x: 1, y: 1).pointer(:wheel, x: 1, y: 1, delta_y: 2, stage: :ended)
    assert_equal [[:press, 1, false, nil], [:press, 2, true, nil], [:release, 2, false, nil], [:move, 0, false, nil], [:wheel, 0, false, :ended]], seen
    assert_raises(ArgumentError) { @driver.pointer(:press, x: 1, y: 1, click_count: 0) }
    assert_raises(ArgumentError) { @driver.pointer(:move, x: 1, y: 1, click_count: 1) }
    assert_raises(ArgumentError) { @driver.pointer(:release, x: 1, y: 1, first_mouse: true) }
    assert_raises(ArgumentError) { @driver.pointer(:press, x: 1, y: 1, stage: :ended) }
    assert_raises(ArgumentError) { @driver.pointer(:wheel, x: 1, y: 1, stage: :late) }
  end

  # allium:GPUI/ClickDetails
  def test_events_without_details_keep_working
    event = GPUI::PointerEvent.new(:move, 1.0, 2.0, 0.0, 0.0, nil, false, false, false, false)
    assert_equal [0, false, nil], [event.click_count, event.first_mouse, event.stage]
  end

  # allium:GPUI/FocusEvents
  def test_focus_events_need_a_focusable_scope
    build = ->(**options) { GPUI::Session.new { |ui| ui.event_scope(key: :one, on_event: ->(_) {}, **options) { |area| area.text("x") } }.snapshot }
    scope = JSON.parse(build.call(focusable: true, bubble: %i[focus_in focus_out])).fetch("children").first
    assert_equal %w[focus_in focus_out], scope.fetch("bubble")
    assert_raises(ArgumentError) { build.call(bubble: %i[focus_in]) }
    assert_raises(ArgumentError) { build.call(focusable: true, capture: %i[focus_in]) }
  end

  # allium:GPUI/GridMinimum
  def test_grid_minimum_is_a_style
    assert_equal({ grid_column_min: :max_content, grid_row_min: :min_content },
                 GPUI.style(grid_column_min: :max_content, grid_row_min: :min_content).pixels)
    assert_raises(ArgumentError) { GPUI.style(grid_column_min: 20) }
  end
end
