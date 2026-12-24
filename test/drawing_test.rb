require "minitest/autorun"
require "gpui"

class DrawingTest < Minitest::Test
  def test_order_and_coordinates
    session = GPUI::Session.new do |ui|
      ui.canvas(width: 100, height: 80) do |c|
        c.rect(0, 0, 90, 70, fill: "#ffffff")
        c.circle(42.5, 40, 20, fill: "#265fa8")
        c.line(0, 0, 100, 80, color: "#202124", width: 2)
      end
    end
    canvas = JSON.parse(session.snapshot).fetch("children").first
    assert_equal ["canvas",100,80], canvas.values_at("kind","width","height")
    shapes = canvas.fetch("shapes")
    assert_equal %w[rect circle line], shapes.map { |s| s.fetch("kind") }
    assert_equal [42.5,40,20,0x265fa8], shapes[1].values_at("x","y","radius","color")
    assert_equal 2, shapes.last.fetch("width")
  end

  def test_invalid
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.canvas(width: -1, height: 1) {} }
      assert_raises(ArgumentError) { ui.canvas(width: 1, height: 1) }
      ui.canvas(width: 20, height: 20) do |c|
        assert_raises(ArgumentError) { c.circle(0,0,0,fill: "#ffffff") }
        assert_raises(ArgumentError) { c.rect(0,0,1,1,fill: "#zzzzzz") }
        assert_raises(ArgumentError) { c.line(0,0,Float::NAN,0,color: "#ffffff") }
      end
    end
  end
end
