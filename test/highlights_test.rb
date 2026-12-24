require "minitest/autorun"
require "gpui"

class HighlightsTest < Minitest::Test
  def test_rebuild_after_edit
    state = GPUI.state("한\n🌐")
    style = lambda do |text, inline|
      assert_predicate text, :frozen?
      text.each_grapheme_cluster { |g| inline.span(g, color: "#112233", italic: true, weight: :bold) }
    end
    session = GPUI::Session.new { |ui| ui.input(state, highlights: style, multiline: true, wrap: true) }
    node = JSON.parse(session.snapshot).fetch("children").first
    spans = node.fetch("highlights")
    assert_equal [3, 4, 8], spans.map { |s| s.fetch("end") }
    assert_equal [0x112233, "bold", true], spans.first.values_at("color", "weight", "italic")
    changed = JSON.parse(session.edit(node.fetch("id"), "👩‍💻x"))
    assert_equal [11, 12], changed.dig("children", 0, "highlights").map { |s| s.fetch("end") }
    assert_empty JSON.parse(session.edit(node.fetch("id"), "")).dig("children", 0, "highlights")
  end

  def test_validation
    field = GPUI.state("é")
    assert_raises(TypeError) { GPUI.build { |ui| ui.input(field, highlights: true) } }
    [
      ->(_, i) { i.span("e"); i.span("́") },
      ->(_, i) { i.span("wrong") },
      ->(s, i) { i.span(s, weight: :huge) },
      ->(s, i) { i.span(s, color: "no") }
    ].each do |bad|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.input(field, highlights: bad) } }
    end
  end
end
