# frozen_string_literal: true
# allium:GPUI/NativePath
require "gpui"
require "minitest/autorun"

class SurfacePathTest < Minitest::Test
  def setup
    @pen = GPUI::Drawing.new(140, 100)
  end

  def test_closed_path_reuses_immutable_curves_and_arcs
    builder = nil
    outline = GPUI::Path.new do |p|
      builder = p
      p.move_to(0, 10)
      p.curve_to(20, 10, 10, 0)
      p.cubic_bezier_to(40, 10, 24, 18, 34, 20)
      p.arc_to(60, 30, rx: 20, ry: 15.5, rotation: 30, large_arc: true, sweep: false)
      p.close
    end
    @pen.path(outline, fill: "#265fa8")
    @pen.path(outline, stroke: "#202124", width: 2)
    fill, stroke = @pen.finish.shapes
    assert_equal %i[move_to curve_to cubic_bezier_to arc_to close], fill[:commands].map { |c| c[:op] }
    assert_equal [20, 15.5, 30, true, false], fill[:commands][3].values_at(:rx, :ry, :rotation, :large_arc, :sweep)
    assert_same fill[:commands], stroke[:commands]
    assert_predicate outline, :frozen?
    assert_predicate stroke[:commands], :frozen?
    assert stroke[:commands].all?(&:frozen?)
    assert_raises(FrozenError) { builder.move_to(30, 30) }
    assert_equal 0x265fa8, fill[:fill]
    assert_equal 0x202124, stroke[:stroke]
  end

  def test_continuous_dash_keeps_one_path_across_vertices
    dash = [4, 2]
    points = [[0, 0], [2, 0], [5, 0], [10, 4]]
    @pen.polyline(points, color: "#202124", dash:)
    @pen.path(stroke: "#202124", dash:) do |p|
      p.move_to(0, 0)
      p.line_to(2, 0)
      p.line_to(5, 0)
    end
    dash.clear
    paths = @pen.finish.shapes
    assert_equal %i[polyline path], paths.map { |item| item[:kind] }
    assert_equal points, paths.first[:points]
    paths.each do |item|
      assert_equal [4, 2], item[:dash]
      assert_predicate item[:dash], :frozen?
    end
  end

  def test_invalid_radius_and_controls
    [0, -1, Float::NAN, Float::INFINITY, 16_777_217].each do |radius|
      assert_raises(ArgumentError) do
        GPUI::Path.new { |p| p.move_to(1, 1); p.arc_to(10, 20, rx: radius, ry: 5) }
      end
    end
    assert_raises(TypeError) { GPUI::Path.new { |p| p.move_to(0, 0); p.arc_to(1, 2, rx: 1, ry: 2, sweep: 1) } }
    assert_raises(ArgumentError) { GPUI::Path.new { |p| p.move_to(0, 0); p.curve_to(1, 2, Float::NAN, 0) } }
  end

  def test_path_rejects_an_invalid_shape_even_with_a_valid_block
    create = proc { |p| p.move_to(0, 0); p.line_to(1, 1) }
    assert_raises(ArgumentError) { @pen.path(false, stroke: "#111111", &create) }
    assert_raises(ArgumentError) { @pen.gradient_path(false, from: "#111111", to: "#222222", &create) }
    assert_empty @pen.finish.shapes
  end

  def test_dimensions_must_remain_positive_after_native_rounding
    outline = GPUI::Path.new { |p| p.move_to(0, 0); p.line_to(1, 1) }
    [1e-99, 2.0**-150].each do |width|
      assert_raises(ArgumentError) { @pen.path(outline, stroke: "#111111", width:) }
      assert_raises(ArgumentError) { @pen.polyline([[0, 0], [5, 5]], color: "#111111", width:) }
    end
    @pen.path(outline, stroke: "#111111", width: 0.25)
    assert_equal [0.25], @pen.finish.shapes.map { |shape| shape.fetch(:width) }
  end

  def test_invalid_path_order_paint_and_dash
    assert_raises(ArgumentError) { GPUI::Path.new {} }
    assert_raises(ArgumentError) { GPUI::Path.new { |p| p.line_to(1, 2) } }
    assert_raises(ArgumentError) { GPUI::Path.new { |p| p.move_to(1, 2); p.close } }
    assert_raises(ArgumentError) { GPUI::Path.new { |p| p.move_to(0, 0); 4096.times { p.line_to(1, 2) } } }
    outline = GPUI::Path.new { |p| p.move_to(1, 2); p.line_to(3, 4) }
    assert_raises(ArgumentError) { @pen.path(outline) }
    assert_raises(ArgumentError) { @pen.path(outline, stroke: "#000000") {} }
    assert_raises(ArgumentError) { @pen.path(outline, fill: "#000000", dash: [2]) }
    [[], [0], [0.001], [-1], [Float::NAN], [Float::INFINITY], [1] * 65].each do |dash|
      assert_raises(ArgumentError) { @pen.path(outline, stroke: "#000000", dash:) }
      assert_raises(ArgumentError) { @pen.polyline([[0, 0], [1, 1]], color: "#000000", dash:) }
    end
    assert_empty @pen.finish.shapes
  end
end
