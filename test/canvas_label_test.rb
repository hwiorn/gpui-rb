# allium:GPUI/CanvasLabel
require "minitest/autorun"
require "gpui"

class CanvasLabelTest < Minitest::Test
  def test_local_label_geometry_and_paint_order
    label = +"거래량 📈"
    session = GPUI::Session.new do |ui|
      ui.canvas(width: 100, height: 40) do |c|
        c.rect(0, 0, 100, 40, fill: "#ffffff")
        c.text(-2.5, 4, label, color: "#265fa8", size: 16)
        c.line(0, 20, 80, 20, color: "#202124")
        c.text(1, 20, "42", color: "#202124")
        label.clear
      end
    end
    shapes = JSON.parse(session.snapshot).dig("children", 0, "shapes")
    assert_equal %w[rect text line text], shapes.map { |s| s.fetch("kind") }
    assert_equal [-2.5, 4, "거래량 📈", 0x265fa8, 16], shapes[1].values_at("x", "y", "content", "color", "size")
    assert_equal 14, shapes.last["size"]
  end

  def test_boundary_and_immutability
    c = GPUI::Drawing.new(10, 10)
    c.text(16_777_216, -16_777_216, "📊" * 1024, size: 256, color: "#FFFFFF")
    label = c.finish.shapes.first[:content]
    assert_predicate label, :frozen?
    assert_equal 4096, label.bytesize
  end

  def test_reject_invalid_labels_without_appending
    c = GPUI::Drawing.new(10, 10)
    draw = ->(s, **opts) { c.text(0, 0, s, color: "#123456", **opts) }
    ["", "\n", "x\r", "\u0085", "x\u2028", "\u2029", "a\0b", "\xFF", "📊" * 1025].each do |s|
      assert_raises(ArgumentError) { draw.call(s) }
    end
    assert_raises(TypeError) { draw.call(2) }
    assert_raises(ArgumentError) { draw.call("x", color: "#12") }
    assert_raises(ArgumentError) { draw.call("x", size: 0) }
    assert_raises(ArgumentError) { draw.call("x", size: 257) }
    assert_raises(TypeError) { draw.call("x", size: 1.2) }
    assert_raises(ArgumentError) { c.text(Float::INFINITY, 0, "x", color: "#ffffff") }
    assert_empty c.finish.shapes
  end
end
