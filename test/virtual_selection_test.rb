# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class VirtualSelectionTest < Minitest::Test
  def test_activation_does_not_read_rows_and_rejects_stale_clicks
    selected = GPUI.state(0)
    hits = []
    model = GPUI::TableModel.new(["ID"], count: 100_000) { flunk "eager read" }
    session = GPUI::Session.new do |ui|
      ui.virtual_table(model, selected:) { |i| hits << i }
    end
    node = JSON.parse(session.snapshot).fetch("children").first
    generation = node.fetch("generation")
    assert_equal 0, node.fetch("selected")
    assert_raises(IndexError) { session.select_row(0, generation, 100_000) }
    assert_raises(IndexError) { session.select_row(0, generation, -1) }
    patch = JSON.parse(session.select_row(0, generation, 99_999))
    assert_equal 99_999, patch.dig("patch", 0, 1, "selected")
    assert_equal 99_999, selected.value
    assert_equal [], JSON.parse(session.select_row(0, generation, 1)).fetch("patch")
    assert_equal [99_999], hits
  end

  def test_state_contract
    model = GPUI::TableModel.new(["ID"], count: 2) { |i| [i.to_s] }
    assert_raises(TypeError) { GPUI.build { |ui| ui.virtual_table(model, selected: GPUI.state("")) } }
    assert_raises(IndexError) { GPUI.build { |ui| ui.virtual_table(model, selected: GPUI.state(2)) } }
    state = GPUI.state(0)
    session = GPUI::Session.new { |ui| ui.virtual_table(model, selected: state) }
    generation = JSON.parse(session.snapshot).dig("children", 0, "generation")
    session.select_row(0, generation, 1)
    assert_equal 1, state.value
  end

  def test_routes_and_original_exception
    previous = GPUI.instance_variable_get(:@windows)
    error = GPUI.instance_variable_get(:@callback_error)
    model = GPUI::TableModel.new(["ID"], count: 1) { flunk }
    exception = IOError.new("selection")
    first = GPUI::Session.new { |ui| ui.virtual_table(model) { raise exception } }
    second = GPUI::Session.new { |ui| ui.virtual_table(model) { flunk } }
    generation = JSON.parse(first.snapshot).dig("children", 0, "generation")
    second.snapshot
    GPUI.instance_variable_set(:@windows, { 12 => first, 13 => second })
    GPUI.instance_variable_set(:@callback_error, nil)
    assert_same exception, assert_raises(IOError) { GPUI.send(:dispatch_row_selection, 12, 0, generation, 0) }
    assert_same exception, GPUI.instance_variable_get(:@callback_error)
  ensure
    GPUI.instance_variable_set(:@windows, previous)
    GPUI.instance_variable_set(:@callback_error, error)
  end

  def test_read_only_and_empty_table
    empty = GPUI::TableModel.new(["ID"], count: 0) { flunk }
    assert_raises(IndexError) { GPUI.build { |ui| ui.virtual_table(empty, selected: GPUI.state(0)) } }
    session = GPUI::Session.new { |ui| ui.virtual_table(empty) }
    node = JSON.parse(session.snapshot).fetch("children").first
    refute node.key?("generation")
    refute node.key?("selected")
    assert_equal [], session.rows(0, 0, 0)
  end

  def test_lazy_tree
    loads = []
    hits = []
    tree = GPUI::Tree.new(["src", "docs"]) do |path|
      loads << path
      path == ["src"] ? ["main.rb"] : []
    end
    render = -> { GPUI.build { |ui| ui.tree(tree) { |path| hits << path } }.children.first.children }
    buttons = render.call
    assert_empty loads
    buttons.first.click
    assert_equal [["src"]], loads
    assert_equal 3, render.call.size
    render.call[1].click
    assert_equal [["src", "main.rb"]], hits
    render.call.first.click
    assert_equal 2, render.call.size
    render.call.first.click
    assert_equal 2, loads.size
    assert_raises(ArgumentError) { GPUI::Tree.new(["x", "x"]) { [] } }
  end
end
