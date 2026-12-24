# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "gpui/testing"

class EditorJourneyTest < Minitest::Test
  # allium:GPUI/EditorJourney
  def test_previous_wrap_and_graphemes
    doc = GPUI::Document.new(name: "x", text: "a é a👩‍💻a")
    assert_nil doc.find_previous
    assert_nil doc.find("e")
    assert_nil doc.find_previous
    assert_equal 0...1, doc.find("a")
    assert_equal 6...7, doc.find_previous
    assert_equal 4...5, doc.find_previous
    assert_equal 6...7, doc.find_next
    assert doc.replace("b")
    assert_equal 4...5, doc.find_previous
    assert_equal "a é a👩‍💻b", doc.text
  end

  # allium:GPUI/EditorJourney
  def test_position_history_validation_and_native_bytes
    doc = GPUI::Document.new(name: "x")
    assert_equal 0...0, doc.go_to(line: 1)
    doc.text = "한👩‍💻\r\n\néa\n"
    doc.save
    doc.text = "changed"
    doc.undo
    session = GPUI::Session.new { |ui| ui.input(doc, multiline: true) }
    field = -> { JSON.parse(session.snapshot).fetch("children").first }
    assert_equal 2...2, doc.go_to(line: 1, column: 3)
    assert_equal [14, 14], doc.byte_selection
    assert_equal 3...3, doc.go_to(line: 2)
    assert_equal 7...7, doc.go_to(line: 4)
    assert_equal 5...5, doc.go_to(line: 3, column: 2)
    assert_equal [20, 20], field.call.fetch("selection")
    revision = field.call.fetch("search_revision")
    doc.go_to(line: 3, column: 2)
    assert_equal revision + 1, field.call.fetch("search_revision")
    refute doc.replace("bad")
    [[0,1],[1,0],[1,4],[2,2],[5,1]].each do |line, column|
      assert_raises(ArgumentError) { doc.go_to(line:, column:) }
    end
    assert_raises(TypeError) { doc.go_to(line: "2") }
    assert_equal 5...5, doc.selection
    assert_equal revision + 1, doc.search_revision
    refute doc.dirty?
    assert doc.redo
    assert_equal "changed", doc.text
  end

  # allium:GPUI/StudioJourney
  def test_current_tab_previous_and_recoverable_position
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/studio.rb", __dir__))
    app.fill("Document text", "x👩‍💻x\nabc").fill("Find", "x").press("Previous")
    assert app.text?("Match at character 3")
    app.press("Previous")
    assert app.text?("Match at character 1")
    app.fill("Line:Column", "2:0").press("Go")
    assert app.text?("Invalid line or column")
    app.fill("Line:Column", "2:3").press("Go")
    assert app.text?("Line 2, column 3")
    app.press("notes.md").fill("Document text", "one").press("Go")
    assert app.text?("Invalid line or column")
    app.fill("Line:Column", "1").press("Go")
    assert app.text?("Line 1, column 1")
    assert app.text?("one")
  ensure
    app&.close
  end
end
