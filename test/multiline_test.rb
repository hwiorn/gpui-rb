require "minitest/autorun"
require "gpui"

class MultilineTest < Minitest::Test
  def test_edit
    note = GPUI.state("한\n\n🌐")
    session = GPUI::Session.new { |ui| ui.input(note, multiline: true) }
    node = JSON.parse(session.snapshot)["children"].first
    assert_equal true, node.fetch("multiline")
    assert_equal note.value, node.fetch("content")
    update = JSON.parse(session.edit(node.fetch("id"), "🌐\n한\n"))
    assert_equal "🌐\n한\n", note.value
    assert_equal note.value, update.dig("children", 0, "content")
  end

  def test_default_and_invalid
    name = GPUI.state("")
    assert_equal false, GPUI.build { |ui| ui.input(name) }.children.first.multiline
    assert_raises(TypeError) { GPUI.build { |ui| ui.input(name, multiline: :yes) } }
  end
end
