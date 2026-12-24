# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class StudioKeysTest < Minitest::Test
  def drive(keys, &render)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, keys) }
    GPUI.run(&render)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_repeated_checkbox_toggles_keep_focus_on_the_same_state
    value = GPUI.state(false)
    drive(%w[tab enter space]) { |ui| ui.checkbox("Visible", value) }
    assert_equal 2, value.version
    refute value.value
  end

  def test_changing_a_tab_or_choice_does_not_break_keyboard_navigation
    %i[choice tabs].each do |kind|
      selected = GPUI.state(kind == :choice ? "A" : 0)
      hits = []
      drive(%w[tab tab enter tab enter]) do |ui|
        if kind == :choice
          ui.choice("Mode", selected, items: %w[A B])
        else
          ui.tabs(%w[A B], selected)
        end
        ui.button("Apply") { hits << selected.value }
      end
      assert_equal [kind == :choice ? "B" : 1], hits, kind.to_s
    end
  end

  def test_tree_branch_stays_focused_when_the_disclosure_marker_changes
    tree = GPUI::Tree.new(["Root"]) { |path| path.size == 1 ? ["Child"] : [] }
    drive(%w[tab enter enter]) { |ui| ui.tree(tree) }
    entries = []
    tree.each_visible { |path, status| entries << [path, status] }
    assert_equal [[["Root"], :collapsed]], entries
  end

  def test_repeated_steppers_keep_the_same_adjustment_target
    values = [GPUI.state(2), GPUI.state(5)]
    drive(%w[tab tab enter enter]) do |ui|
      values.each_with_index { |value, index| ui.stepper("Count #{index}", value, min: 0, max: 10) }
    end
    assert_equal [4, 5], values.map(&:value)
  end

  # allium:GPUI/GridHead
  def test_keyboard_sorts_headers_without_losing_the_identity_of_the_selected_row
    grid = GPUI::DataGrid.new(%w[SKU Count], rows: [["A", 2], ["B", 1], ["C", 3]])
    opened = []
    drive(%w[tab tab enter tab down enter home space]) do |ui|
      ui.data_grid(grid, height: 48, widths: [100, nil], focus_key: :inventory) do |row|
        opened << row.first
      end
    end
    assert_equal({ 1 => :asc }, grid.order)
    assert_equal %w[C B], opened
    assert_equal "B", grid.selected_key
  end

  # allium:GPUI/Document allium:GPUI/CodeEditor
  def test_document_search_selection_is_editable_and_keyboard_history_reaches_ruby
    source = "code\n서울🍎\n끝"
    document = GPUI::Document.new(name: "text", text: source)
    document.find("서울🍎")
    changes = []
    drive(%w[tab backspace ctrl-z ctrl-y ctrl-z]) do |ui|
      ui.input(document, visible_lines: 2, line_numbers: true, multiline: true, wrap: true,
               on_change: ->(text) { changes << text })
    end
    assert_equal ["code\n\n끝", source, "code\n\n끝", source], changes
    assert_equal source, document.text
    refute document.dirty?
    assert document.redo?
  end

  # allium:GPUI/EditorJourney
  def test_reposition_a_visible_document_then_edit_at_the_byte_boundary
    document = GPUI::Document.new(name: "note", text: "a\n한👩‍💻b\nc")
    drive(%w[tab enter tab backspace]) do |ui|
      ui.button("Go") { document.go_to(line: 2, column: 3) }
      ui.input(document, multiline: true, visible_lines: 1)
    end
    assert_equal "a\n한b\nc", document.value
    assert document.undo
    assert_equal "a\n한👩‍💻b\nc", document.value
  end

  # allium:GPUI/Document allium:GPUI/AtomicHistory
  def test_wrapped_search_reselects_the_same_range_after_manual_movement
    document = GPUI::Document.new(name: "find", text: "ABC: Seoul OK")
    document.find("Seoul")
    drive(%w[tab right tab enter shift-tab backspace]) do |ui|
      ui.input(document, multiline: true, visible_lines: 2, line_numbers: true)
      ui.button("Find next") { document.find_next }
    end
    assert_equal "ABC:  OK", document.text
  end

  def test_missing_search_collapses_previous_match_at_the_caret
    document = GPUI::Document.new(name: "miss", text: "ABC: Seoul OK")
    document.find("Seoul")
    drive(%w[tab tab enter shift-tab backspace]) do |ui|
      ui.input(document, multiline: true, visible_lines: 2)
      ui.button("Find") { document.find("missing") }
    end
    assert_equal "ABC: Seou OK", document.text
  end

  def test_unrelated_refresh_does_not_reselect_an_old_search
    document = GPUI::Document.new(name: "refresh", text: "ABC: Seoul OK")
    document.find("Seoul")
    counter = GPUI.state(0)
    drive(%w[tab right tab enter shift-tab backspace]) do |ui|
      ui.input(document, multiline: true, visible_lines: 2)
      # One action whose counter changes, not a replacement button.
      ui.button("Refresh #{counter.value}", focus_key: :refresh) { counter.value += 1 }
    end
    assert_equal 1, counter.value
    assert_equal "ABC: Seou OK", document.text
  end

  # allium:GPUI/CodeEditor allium:GPUI/ResponsiveViewport
  def test_changing_visible_lines_preserves_the_caret
    document = GPUI::Document.new(name: "resize", text: "ABC\nXYZ")
    lines = GPUI.state(2)
    drive(%w[tab right tab enter shift-tab backspace]) do |ui|
      ui.input(document, multiline: true, line_numbers: true, visible_lines: lines.value)
      ui.button("Resize") { lines.value += 1 }
    end
    assert_equal 3, lines.value
    assert_equal "BC\nXYZ", document.text
  end

  def test_changing_line_numbers_and_wrap_preserves_a_manual_selection
    document = GPUI::Document.new(name: "reflow", text: "A한🍎B\nXYZ")
    compact = GPUI.state(false)
    drive(%w[tab right shift-right shift-right tab enter shift-tab backspace]) do |ui|
      ui.input(document, multiline: true, line_numbers: compact.value, wrap: compact.value)
      ui.button("Reflow") { compact.value = true }
    end
    assert compact.value
    assert_equal "AB\nXYZ", document.text
  end

  def test_presentation_changes_keep_the_non_document_undo_history
    text = GPUI.state("abc")
    lines = GPUI.state(2)
    drive(%w[tab backspace tab enter shift-tab ctrl-z]) do |ui|
      ui.input(text, multiline: true, visible_lines: lines.value)
      ui.button("Resize") { lines.value += 1 }
    end
    assert_equal 3, lines.value
    assert_equal "abc", text.value
  end

  def test_keyboard_history_only_changes_the_focused_document
    one = GPUI::Document.new(name: "a", text: "a\n1")
    two = GPUI::Document.new(name: "b", text: "b\n2")
    drive(%w[tab down end backspace tab down end backspace ctrl-z]) do |ui|
      [one, two].each { |doc| ui.input(doc, multiline: true, visible_lines: 2, line_numbers: true) }
    end
    assert_equal ["a\n", "b\n2"], [one.text, two.text]
    assert one.undo?
    assert two.redo?
  end
end
