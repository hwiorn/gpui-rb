# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class DataGridTest < Minitest::Test
  def setup
    @rows = [["A", "Red", 2], ["B", "blue", 11], ["C", "blue", 2], ["D", "blue", 2]]
    @grid = GPUI::DataGrid.new(%w[SKU Color Stock], rows: @rows)
  end

  def table(grid = @grid, &block)
    GPUI.build { |ui| ui.data_grid(grid, &block) }.children.first.children.grep(GPUI::VirtualTable).first
  end

  def values
    result = []
    table.model.each_range(0, @grid.count) { |_, cells| result << cells.first }
    result
  end

  def test_numeric_stable_multi_sort_and_key_preservation
    @grid.select("C")
    @grid.sort_by(1)
    @grid.sort_by(2, direction: :desc, append: true)
    assert_equal %w[B C D A], values
    assert_equal 1, table.selected.value
    @grid.search(" BLUE ")
    assert_equal %w[B C D], values
    @grid.replace([["C", "blue", 23], ["B", "blue", 11]])
    assert_equal ["C", "blue", 23], @grid.selected
    assert_equal 0, table.selected.value
    @grid.replace([["E", "blue", 3]])
    assert_equal "E", @grid.selected_key
  end

  def test_empty_reset_and_sort_buttons
    @grid.select("D")
    @grid.search("nothing")
    assert_nil @grid.selected
    assert_nil table
    @grid.reset
    assert_equal "D", @grid.selected_key
    header = GPUI.build { |ui| ui.data_grid(@grid) }.children.first.children.first
    header.children.grep(GPUI::Button).last.click
    assert_equal %w[A C D B], values
    @grid.replace([])
    assert_equal 0, @grid.total
    assert_nil @grid.selected
  end

  def test_stale_table_and_live_selection
    hits = []
    previous = table { |row| hits << row }
    previous.selected.value = 1
    assert_equal "B", @grid.selected_key
    assert_empty hits
    @grid.replace([["Z", "black", 8]])
    previous.activation.call(0)
    previous.selected.value = 2
    assert_empty hits
    assert_equal "Z", @grid.selected_key
    previous.model.each_range(0, 1) { |_, row| assert_equal "A", row.first }
    table { |row| hits << row }.activation.call(0)
    assert_equal [@grid.selected], hits
  end

  def test_cached_projection_and_lazy_formatting
    formatted = []
    grid = GPUI::DataGrid.new(%w[ID Amount], rows: Array.new(100_000) { |i| [i, i * 10] }) do |column, value|
      formatted << column
      value.to_s
    end
    model = table(grid).model
    assert_same model, table(grid).model
    assert_empty formatted
    model.each_range(99_998, 100_000) { |index, cells| assert_equal index.to_s, cells.first }
    assert_equal [0, 1, 0, 1], formatted
  end

  def test_hidden_selection_restores_unless_the_user_selects_another_row
    @grid.select("D")
    @grid.search("red")
    assert_equal "A", @grid.selected_key
    @grid.reset
    assert_equal "D", @grid.selected_key
    @grid.search("red")
    @grid.select("A")
    @grid.reset
    assert_equal "A", @grid.selected_key
    @grid.update(["A", "Red", 12])
    assert_equal 12, @grid.selected.last
  end

  def test_validation_is_atomic
    [[["a"]], [@rows[0], @rows[0]], [[nil, "name", 0]], [["A", "red", Float::INFINITY]]].each do |bad|
      assert_raises(ArgumentError) { @grid.replace(bad) }
    end
    @rows.first[0] = "renamed"
    assert_equal "A", @grid.selected_key
    assert_predicate @grid.selected, :frozen?
    assert_raises(IndexError) { @grid.sort_by(-1) }
    assert_raises(ArgumentError) { @grid.sort_by(1, direction: :other) }
    assert_raises(KeyError) { @grid.select("missing") }
    assert_equal 4, @grid.total
  end

  def test_sort_headers_match_the_virtual_columns_and_keep_the_row_labels
    grid = @grid
    session = GPUI::Session.new do |ui|
      ui.data_grid(grid, widths: [90, nil, 88], alignments: [:left, :center, :right])
    end
    head, body = JSON.parse(session.snapshot).fetch("children").first.fetch("children")
    assert_equal false, body["show_header"]
    assert_equal %w[SKU Color Stock], body.fetch("headers")
    assert_equal 0, head.fetch("gap")
    styles = head.fetch("children").map { |item| item.fetch("style") }
    assert_equal [90, 0, 88], styles.map { |style| style["width"] }
    assert_equal 1, styles[1]["grow"]
    assert_equal %w[left center right], styles.map { |style| style["text_align"] }
    assert styles.all? { |s| s["truncate"] }
  ensure
    session&.close
  end

  def test_header_click_promotes_column_preserving_ties_and_ignores_stale_buttons
    header = -> { GPUI.build { |ui| ui.data_grid(@grid) }.children.first.children.first.children }
    @grid.select("B")
    first = header.call
    first.fetch(0).click
    first.fetch(1).click
    assert_equal [0], @grid.order.keys
    header.call.fetch(2).click
    assert_equal [2, 0], @grid.order.keys
    assert_equal %w[A C D B], values
    header.call.fetch(2).click
    assert_equal %w[B A C D], values
    header.call.fetch(0).click
    assert_equal [0, 2], @grid.order.keys
    assert_equal %w[A B C D], values
    assert_equal "B", @grid.selected_key
  end

  def test_custom_headers_do_not_change_other_tables_or_allow_invalid_column_options
    model = table.model
    root = GPUI.build do |ui|
      ui.virtual_table(model)
      ui.virtual_table(model, show_header: false)
    end
    assert_equal [true, false], root.children.map(&:show_header)
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.virtual_table(model, show_header: "false") } }
    @grid.search("missing")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.data_grid(@grid, widths: [5]) } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.data_grid(@grid, height: 0) } }
    assert_raises(ArgumentError) { @grid.sort_by(0, append: 1) }
  end

  def test_refining_search_reuses_order_and_normalized_cells
    reads = []
    tracked = Class.new(String) do
      define_method(:downcase) { reads << self; super() }
    end
    @grid = GPUI::DataGrid.new(%w[ID Name], rows: [["A", tracked.new("Red")], ["B", tracked.new("REDO")]])
    @grid.sort_by(1)
    @grid.search("re")
    assert_equal %w[A B], values
    reads.clear
    @grid.search("redO")
    assert_equal %w[B], values
    @grid.search("R")
    assert_equal %w[A B], values
    assert_empty reads
    @grid.update(["A", "Blue"])
    assert_equal %w[B], values
    @grid.search("blue")
    assert_equal %w[A], values
  end

  def test_numeric_equality_and_stable_tie_order_across_typed_cells
    @grid = GPUI::DataGrid.new(%w[ID Value], rows:
      [["x", 1], ["y", 1.0], ["z", 1], ["s", "ONE"], ["t", "one"], ["n", -1.2]])
    @grid.sort_by(1, direction: :desc)
    assert_equal %w[s t x y z n], values
    @grid.sort_by(1)
    assert_equal %w[n x y z s t], values
    @grid.search("x\u00001")
    assert_equal 0, @grid.count
  end
end
