# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class SurfaceGridPlatformTest < Minitest::Test
  # allium:GPUI/NativeGrid
  def test_grid_rows_and_column_span_use_measured_native_tracks_and_gaps
    boxes = []
    draw do |ui|
      ui.div(display: :grid, columns: 3, rows: 2, gap: 5, style: GPUI.style(width: 310, height: 125),
             on_children_prepainted: ->(bounds) { boxes.replace(bounds) }) do |grid|
        grid.div(style: GPUI.style(column_start: 1, column_span: 2, row_start: 1))
        grid.div(style: GPUI.style(column_start: 3, row_start: 1, row_end: -1))
        grid.div(style: GPUI.style(column_end: 3, column_span: 2, row_start: 2))
      end
    end
    assert_equal 3, boxes.length
    first, side, bottom = boxes
    assert_in_delta 205, first.width
    assert_in_delta 60, first.height
    assert_in_delta 210, side.x - first.x
    assert_in_delta 100, side.width
    assert_in_delta 125, side.height
    assert_in_delta 65, bottom.y - first.y
    assert_in_delta first.x, bottom.x
    assert_in_delta first.width, bottom.width
  end

  def test_grid_rows_with_explicit_line_end_and_row_span_on_real_children
    boxes = {}
    draw do |ui|
      ui.grid(columns: 3, rows: 3, style: GPUI.style(width: 300, height: 180)) do |grid|
        left = GPUI.style(row_start: 1, row_span: 2, column_start: 1, column_end: 3)
        right = GPUI.style(row_end: -1, row_span: 2, column_start: -2, column_end: -1)
        grid.measured_canvas(style: left) { |_, box| boxes[:left] = box }
        grid.measured_canvas(style: right) { |_, box| boxes[:right] = box }
      end
    end
    left, right = boxes.fetch_values(:left, :right)
    assert_in_delta 200, left.width
    assert_in_delta 120, left.height
    assert_in_delta 100, right.width
    assert_in_delta 120, right.height
    assert_in_delta 200, right.x - left.x
    assert_in_delta 60, right.y - left.y
  end

  def test_grid_parent_align_and_justify_are_applied_instead_of_discarded
    # GPUI uses fractional columns. A gutter wider than the container leaves
    # -20px of free space, making justify-content observable on the second track.
    positions = {}
    [:start, :end].each do |mode|
      draw do |ui|
        box = GPUI.style(width: 100, height: 60, align: mode, justify: mode)
        ui.grid(columns: 2, rows: 1, gap: 120, style: box) do |grid|
          child = GPUI.style(width: 10, height: 10, column_start: 2)
          grid.measured_canvas(style: child) { |_, bounds| positions[mode] = bounds }
        end
      end
    end
    start, finish = positions.fetch_values(:start, :end)
    assert_in_delta 50, finish.y - start.y
    assert_in_delta 20, start.x - finish.x
  end

  def test_invalid_placement_wire_fails_before_native_layout
    session = GPUI::Session.new do |ui|
      ui.grid(columns: 2, rows: 2) { |grid| grid.div }
      ui.div(display: :grid, rows: 1)
    end
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    grid, div = frame.fetch("children")
    [{ "rows" => 0 }, { "columns" => 10_001 }, { "gap" => -1 }].each do |change|
      frame["children"] = [grid.merge(change)]
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
    frame["children"] = [div.merge("display" => "row")]
    assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    frame["children"] = [grid]
    [
      { column_span: 0 }, { row_span: 10_001 }, { column_start: 0 }, { row_end: -10_002 },
      { row_start: -1, row_end: -2 }, { column_start: 1, column_end: 2, column_span: 1 }
    ].each do |placement|
      grid.fetch("children").first["style"] = placement
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  ensure
    session&.close
  end

  private

  def draw(&block)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, []) }
    GPUI.run(&block)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
