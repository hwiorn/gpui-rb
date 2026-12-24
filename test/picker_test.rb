# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class PickerTest < Minitest::Test
  def setup
    @selected = GPUI.state("Berlin")
    @items = ["Boston".dup, "Berlin", "Seoul"]
    @picker = GPUI::Picker.new(@items, selected: @selected)
    @calls = []
  end

  def table
    GPUI.build { |ui| ui.picker("City", @picker) { |item| @calls << item } }.children.last.children.last
  end

  def test_filter_and_stale_activation
    @items[0].clear
    @items.clear
    initial = table
    assert_equal 1, initial.selected.value
    @picker.query.value = "b"
    filtered = table
    assert_equal 2, filtered.model.count
    assert_equal 1, filtered.selected.value
    @picker.query.value = "OST"
    only = table
    assert_equal 0, only.selected.value
    initial.activation.call(0)
    assert_empty @calls
    assert_equal "Berlin", @selected.value
    only.activation.call(0)
    assert_equal "Boston", @selected.value
    assert_equal ["Boston"], @calls
  end

  def test_navigation_preserves_cursor_without_committing
    first = table
    first.selected.value = 2
    assert_same first.selected, table.selected
    assert_equal 2, table.selected.value
    assert_equal "Berlin", @picker.selected.value
    assert_empty @calls
    @picker.query.value = "No match"
    assert_equal 0, table.model.count
    assert_nil table.selected
    assert_nil table.activation
  end

  def test_lazy_rows_without_callback
    session = GPUI::Session.new { |ui| ui.picker("City", @picker, height: 125) }
    data = JSON.parse(session.snapshot).fetch("children").first.fetch("children")
    assert_includes data.first.fetch("content"), "Berlin"
    assert_equal "input", data[1].fetch("kind")
    node = data.last
    assert_equal 125, node.fetch("height")
    assert_equal [["Seoul"]], session.rows(node.fetch("id"), 2, 3)
    session.select_row(node.fetch("id"), node.fetch("generation"), 2)
    assert_equal "Seoul", @selected.value
  end

  def test_validation
    assert_raises(ArgumentError) { GPUI::Picker.new(["Berlin", "Berlin"], selected: @selected) }
    assert_raises(ArgumentError) { GPUI::Picker.new(["Paris"], selected: @selected) }
    assert_raises(TypeError) { GPUI::Picker.new([1], selected: @selected) }
    assert_raises(TypeError) { GPUI::Picker.new(@items, selected: GPUI.state(1)) }
    assert_raises(TypeError) { GPUI.build { |ui| ui.picker("City", nil) } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.picker(1, @picker) } }
  end

  def test_blank_or_invalid_choice_and_blank_label_are_rejected
    [" ", "", String.new("\xFF", encoding: Encoding::UTF_8)].each do |name|
      assert_raises(ArgumentError) { GPUI::Picker.new(["Berlin", name], selected: @selected) }
    end
    root = GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.picker(" ", @picker) }
      assert_raises(ArgumentError) { ui.picker("City", @picker, height: 0) }
    end
    assert_empty root.children
  end

  def test_external_choice_must_belong_to_items_even_with_empty_matches
    @picker.query.value = "no match"
    @selected.value = "unlisted"
    assert_raises(ArgumentError) { table }
    @selected.value = "Seoul"
    assert_equal 0, table.model.count
  end

  def test_unicode_filter_preserves_original_text
    @picker = GPUI::Picker.new(["서울", "경기", "Straße"], selected: GPUI.state("서울"))
    @picker.query.value = "울"
    results = table
    assert_equal 1, results.model.count
    results.activation.call(0)
    @picker.query.value = "STRASSE"
    table.activation.call(0)
    assert_equal ["서울", "Straße"], @calls
  end

  def test_delayed_activation_cannot_overwrite_a_new_external_selection
    session = GPUI::Session.new { |ui| ui.picker("City", @picker) { |city| @calls << city } }
    list = JSON.parse(session.snapshot).dig("children", 0, "children", 2)
    session.start
    @selected.value = "Seoul"
    session.select_row(list.fetch("id"), list.fetch("generation"), 0)
    assert_equal "Seoul", @selected.value
    assert_empty @calls
  ensure
    session&.close
  end
end
