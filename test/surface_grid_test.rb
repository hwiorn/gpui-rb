# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class SurfaceGridTest < Minitest::Test
  # allium:GPUI/NativeGrid
  def test_grid_rows_and_columns_reach_the_native_layout_and_div
    style = GPUI.style(align: :end, justify: :between, height: 120)
    nodes = snapshot do |ui|
      ui.grid(columns: 4, rows: 3, gap: 7, style:) { |cell| cell.text("Layout") }
      ui.div(display: :grid, columns: 2, rows: 6, gap: 9, style:) { |cell| cell.text("Div") }
    end
    assert_equal ["grid", 4, 3, 7], nodes[0].values_at("kind", "columns", "rows", "gap")
    assert_equal ["div", "grid", 2, 6, 9], nodes[1].values_at("kind", "display", "columns", "rows", "gap")
    nodes.each do |node|
      assert_equal %w[end between], node.fetch("style").values_at("align", "justify")
    end
  end

  def test_default_grid_tracks_and_legacy_layouts_remain_compact
    nodes = snapshot do |ui|
      ui.grid(columns: 2) {}
      ui.grid(rows: 2) {}
      ui.div(display: :grid)
      ui.div(display: :column)
      ui.row {}
    end
    assert_equal [2, 1, 1, nil, nil], nodes.map { |node| node["columns"] }
    assert_equal [nil, 2, nil, nil, nil], nodes.map { |node| node["rows"] }
    nodes.values_at(0, 2, 3, 4).each { |node| refute node.key?("rows") }
    nodes.last(2).each { |node| refute node.key?("columns") }
    legacy = GPUI::Layout.new(:column, 0, [].freeze, GPUI.style, nil)
    assert_nil legacy.rows
  end

  def test_column_span_row_span_start_and_end_are_independent_and_immutable
    base = GPUI.style(column_span: 2, row_start: 1, row_end: 3)
    placed = base.merge(GPUI.style(column_start: 2))
    refute base.column_start
    assert_equal 2, placed.column_start
    assert_equal 2, placed.column_span
    grid = snapshot do |ui|
      ui.grid(columns: 4, rows: 3) do |cell|
        cell.button("A", style: placed) {}
        cell.text("B", style: GPUI.style(column_end: -1, column_span: 1, row_span: 2))
        cell.div(style: GPUI.style(row_end: -1, column_start: 1, column_end: -1))
      end
    end.first
    first, second, third = grid.fetch("children").map { |node| node.fetch("style") }
    assert_equal [2, 2, 1, 3], first.values_at("column_start", "column_span", "row_start", "row_end")
    assert_equal [-1, 1, 2], second.values_at("column_end", "column_span", "row_span")
    assert_equal [-1, 1, -1], third.values_at("row_end", "column_start", "column_end")
  end

  def test_invalid_placement_rejects_zero_reversed_and_ambiguous_axis_values
    %i[row column].each do |axis|
      span = :"#{axis}_span"
      first = :"#{axis}_start"
      last = :"#{axis}_end"
      [0, -1, 10_001, 1.5, "2", true].each do |value|
        assert_raises(ArgumentError) { GPUI.style(span => value) }
      end
      [0, 10_002, -10_002, 1.5, "1", false].each do |value|
        assert_raises(ArgumentError) { GPUI.style(first => value) }
        assert_raises(ArgumentError) { GPUI.style(last => value) }
      end
      [[1, 1], [3, 2], [-1, -2]].each do |start_line, end_line|
        assert_raises(ArgumentError) { GPUI.style(first => start_line, last => end_line) }
      end
      assert_raises(ArgumentError) { GPUI.style(first => 1, last => -1, span => 2) }
      assert_raises(ArgumentError) { GPUI.style(first => 1, span => 2).merge(GPUI.style(last => 4)) }
    end
  end

  def test_invalid_grid_tracks_are_rejected_before_building_children
    [0, -1, 10_001, 65_536, 2.0, true, "2"].each do |size|
      [:columns, :rows].each do |axis|
        assert_raises(ArgumentError) { GPUI.build { |ui| ui.grid(axis => size) { flunk } } }
        assert_raises(ArgumentError) { GPUI.build { |ui| ui.div(display: :grid, **{ axis => size }) { flunk } } }
      end
    end
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.div(columns: 2) } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.div(display: :row, rows: 1) } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.grid(gap: 65_536) {} } }
  end

  def test_nested_grid_in_a_lazy_item_keeps_child_placement
    session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 2) do |row, i|
        row.grid(columns: 3, rows: 1) { |cell| cell.text(i.to_s, style: GPUI.style(column_span: 3)) }
      end
    end
    generation = JSON.parse(session.snapshot).dig("children", 0, "generation")
    grid = JSON.parse(session.list_items(0, generation, 1, 2)).first
    assert_equal [3, 1], grid.values_at("columns", "rows")
    assert_equal 3, grid.dig("children", 0, "style", "column_span")
  ensure
    session&.close
  end

  def test_responsive_example_uses_native_grid_lines_on_both_sides_of_the_breakpoint
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/grid_layout.rb", __dir__))
    [[399, 1, 7], [400, 5, 5]].each do |width, columns, rows|
      app.resize(width, 500)
      grid = JSON.parse(app.snapshot).fetch("children").first
      assert_equal ["grid", columns, rows], grid.values_at("kind", "columns", "rows")
      assert_equal 5, grid.fetch("children").size
      assert_equal [1, -1], grid.dig("children", 0, "style").values_at("column_start", "column_end")
      assert app.text?("Header — #{width}")
      assert app.text?("Content")
      assert app.text?("Footer")
    end
  ensure
    app&.close
  end

  private

  def snapshot(&block)
    session = GPUI::Session.new(&block)
    JSON.parse(session.snapshot).fetch("children")
  ensure
    session&.close
  end
end
