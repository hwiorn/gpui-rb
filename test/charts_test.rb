require "minitest/autorun"
require "gpui"

class ChartsTest < Minitest::Test
  def test_geometry_is_independent_and_frozen
    points = [[0, 0], [12.5, 15], [20, 0]]
    drawing = GPUI::Drawing.new(30, 30)
    drawing.polyline(points, color: "#265fa8", width: 1.5)
    drawing.polygon(points, fill: "#f1f3f4")
    points.first[0] = 19
    points.clear
    line, area = drawing.finish.shapes
    [line, area].each do |shape|
      assert_equal [[0, 0], [12.5, 15], [20, 0]], shape.fetch(:points)
      assert_predicate shape[:points], :frozen?
      assert shape[:points].all?(&:frozen?)
    end
    assert_equal [:polyline, 0x265fa8, 1.5], line.values_at(:kind, :color, :width)
    assert_equal [:polygon, 0xf1f3f4], area.values_at(:kind, :color)
  end

  def test_reject_invalid_geometry_before_appending
    c = GPUI::Drawing.new(30, 30)
    assert_raises(TypeError) { c.polyline(nil, color: "#ffffff") }
    assert_raises(ArgumentError) { c.polygon([[0, 0], [2, 1]], fill: "#ffffff") }
    assert_raises(ArgumentError) { c.polyline([[0, 0]], color: "#ffffff") }
    assert_raises(ArgumentError) { c.polyline([[0, 0]] * 4097, color: "#ffffff") }
    assert_raises(ArgumentError) { c.polyline([[0, 0], [2, 1]], color: "#ffffff", width: 0) }
    assert_raises(ArgumentError) { c.polyline([[0, 0], [2, 1]], color: "red") }
    [[1], [1, 2, 3], [Float::INFINITY, 0], [0, Float::NAN], [16_777_217, 0]].each do |point|
      assert_raises(ArgumentError) { c.polyline([[0, 0], point], color: "#ffffff") }
    end
    assert_empty c.finish.shapes
  end

  def test_snapshot_preserves_order_and_local_coordinates
    session = GPUI::Session.new do |ui|
      ui.canvas(width: 120, height: 60) do |c|
        c.polygon([[0, 0], [30, 10], [0, 30]], fill: "#ffffff")
        c.polyline([[-2, 5], [30, 10]], color: "#202124")
      end
    end
    area, line = JSON.parse(session.snapshot).dig("children", 0, "shapes")
    assert_equal %w[polygon polyline], [area["kind"], line["kind"]]
    assert_equal [[-2, 5], [30, 10]], line["points"]
    assert_equal 1, line["width"]
  end
end
