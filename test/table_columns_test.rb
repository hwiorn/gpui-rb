# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class TableColumnsTest < Minitest::Test
  def setup
    @reads = []
    @model = GPUI::TableModel.new(%w[Symbol Venue Price], count: 100_000) do |row|
      @reads << row
      ["SIM#{row}", "Demo", row.to_s]
    end
  end

  def test_default_frame_is_unchanged
    session = GPUI::Session.new { |ui| ui.virtual_table(@model) }
    assert_equal({ "kind" => "virtual_table", "id" => 0, "count" => 100_000,
                   "headers" => @model.headers, "height" => 320 },
                 JSON.parse(session.snapshot).fetch("children").first)
    assert_empty @reads
  end

  def test_layout_copies_and_lazy_rows
    widths = [1, nil, 65_535]
    alignments = %i[left center right]
    session = GPUI::Session.new do |ui|
      node = ui.virtual_table(@model, widths:, alignments:)
      assert_predicate node.widths, :frozen?
      assert_predicate node.alignments, :frozen?
      widths.clear
      alignments.clear
    end
    node = JSON.parse(session.snapshot).fetch("children").first
    assert_equal [1, nil, 65_535], node.fetch("widths")
    assert_equal %w[left center right], node.fetch("alignments")
    assert_empty @reads
    assert_equal [["SIM99999", "Demo", "99999"]], session.rows(0, 99_999, 100_000)
    assert_equal [99_999], @reads
  end

  def test_independent_options
    session = GPUI::Session.new do |ui|
      ui.virtual_table(@model, widths: [80, nil, 90])
      ui.virtual_table(@model, alignments: %i[left center right])
    end
    widths, alignments = JSON.parse(session.snapshot).fetch("children")
    refute widths.key?("alignments")
    refute alignments.key?("widths")
  end

  def test_invalid_columns_are_rejected_before_append
    root = GPUI.build do |ui|
      assert_raises(TypeError) { ui.virtual_table(@model, widths: 20) }
      assert_raises(TypeError) { ui.virtual_table(@model, alignments: :left) }
      [[1], [1, nil, 0], [1, 1.5, nil], [1, -1, 3], [nil, 65_536, 1]].each do |widths|
        assert_raises(ArgumentError) { ui.virtual_table(@model, widths:) }
      end
      [%i[left], %i[left center top], [:left, nil, :right]].each do |alignments|
        assert_raises(ArgumentError) { ui.virtual_table(@model, alignments:) }
      end
    end
    assert_empty root.children
  end

  def test_navigation_is_not_activation
    previous = GPUI.instance_variable_get(:@windows)
    error = GPUI.instance_variable_get(:@callback_error)
    selected = GPUI.state(0)
    hits = []
    session = GPUI::Session.new { |ui| ui.virtual_table(@model, selected:) { |row| hits << row } }
    GPUI.instance_variable_set(:@windows, { 12 => session })
    token = JSON.parse(session.snapshot).dig("children", 0, "generation")
    patch = JSON.parse(GPUI.send(:dispatch_row_selection, 12, 0, token, 99_999, false))
    assert_equal 99_999, selected.value
    assert_empty hits
    assert_equal [], JSON.parse(session.select_row(0, token, 1, false)).fetch("patch")
    assert_equal 99_999, selected.value
    GPUI.send(:dispatch_row_selection, 12, 0, patch.dig("patch", 0, 1, "generation"), 99_999)
    assert_equal [99_999], hits
    assert_empty @reads
  ensure
    GPUI.instance_variable_set(:@windows, previous)
    GPUI.instance_variable_set(:@callback_error, error)
  end
end
