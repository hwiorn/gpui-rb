require "gpui"
require "minitest/autorun"

class RichTextTest < Minitest::Test
  def test_one_node_with_ordered_spans
    node = GPUI::Session.new do |ui|
      ui.rich_text(size: 20, style: GPUI.style(width: 140)) do |r|
        r.span("한글")
        r.span("⭐", color: "#265fa8", weight: :bold, italic: true)
      end
    end
    children = JSON.parse(node.snapshot).fetch("children")
    assert_equal ["rich_text"], children.map { |n| n["kind"] }
    text = children.first
    assert_equal 20, text["size"]
    assert_equal 140, text.dig("style", "width")
    assert_equal ["한글", "⭐"], text["spans"].map { |s| s["content"] }
    assert_equal [0x265fa8, "bold", true], text["spans"].last.values_at("color", "weight", "italic")
  end

  def test_stable_spans
    label = +"Hi"
    color = +"#ffffff"
    tree = GPUI.build do |ui|
      ui.rich_text { |r| r.span(label, color:) }
    end
    label.clear
    color.clear
    spans = tree.children.first.spans
    assert_predicate spans, :frozen?
    assert_predicate spans.first.content, :frozen?
    assert_equal "Hi", spans.first.content
    assert_equal 0xffffff, spans.first.color
  end

  def test_limits
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.rich_text }
      assert_raises(ArgumentError) { ui.rich_text {} }
      assert_raises(ArgumentError) { ui.rich_text(size: 0) { |r| r.span("x") } }
      assert_raises(ArgumentError) { ui.rich_text { |r| r.span("x", color: "red") } }
      assert_raises(ArgumentError) { ui.rich_text { |r| r.span("x", weight: :heavy) } }
      assert_raises(TypeError) { ui.rich_text { |r| r.span("x", italic: :yes) } }
      assert_raises(TypeError) { ui.rich_text { |r| r.span(4) } }
      assert_raises(ArgumentError) { ui.rich_text { |r| r.span("x" * 262_145) } }
      assert_raises(ArgumentError) { ui.rich_text { |r| 4097.times { r.span("x") } } }
      assert_raises(ArgumentError) { ui.rich_text { |r| r.span("한" * 87_382) } }
      assert_raises(ArgumentError) { ui.rich_text { |r| r.span("\xff") } }
      assert_empty ui.children
    end
  end
end
