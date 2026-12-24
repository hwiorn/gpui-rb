# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class PaintPrimitivesTest < Minitest::Test
  # allium:GPUI/GpuiPorts
  def test_layer_order_and_native_attributes
    session = GPUI::Session.new do |ui|
      ui.canvas(width: 120, height: 100) do |pen|
        pen.shadow(5, 8, 90, 60, color: "#102A43", dx: -2.5, dy: 3, blur: 8, spread: -1, radius: 6, opacity: 0.25)
        pen.rect(5, 8, 90, 60, fill: "#ffffff", radius: 6, opacity: 0.5)
        pen.gradient(5, 8, 90, 60, from: "#e60023", to: "#0055EE", angle: 135,
                     start: 0.5, stop: 0.5, space: :oklab, radius: 6)
        pen.pattern(5, 8, 90, 60, color: "#123456", stripe: 4.5, gap: 9, radius: 6)
        pen.shadow(5, 8, 90, 60, color: "#252525", inset: true, blur: 4, spread: 2)
      end
    end
    shapes = JSON.parse(session.snapshot).dig("children", 0, "shapes")
    assert_equal %w[shadow rect gradient pattern shadow], shapes.map { |s| s.fetch("kind") }
    assert_equal [5, 8, 90, 60, 0x102a43, -2.5, 3, 8, -1, 6, 0.25, false],
                 shapes.first.values_at("x", "y", "width", "height", "color", "dx", "dy", "blur", "spread", "radius", "opacity", "inset")
    assert_equal [6, 0.5], shapes[1].values_at("radius", "opacity")
    assert_equal [0xe60023, 0x0055ee, 135, 0.5, 0.5, "oklab", 6],
                 shapes[2].values_at("color", "to", "angle", "start", "stop", "space", "radius")
    assert_equal [0x123456, 4.5, 9, 6], shapes[3].values_at("color", "stripe", "gap", "radius")
    assert_equal [true, 4, 2], shapes.last.values_at("inset", "blur", "spread")
  end

  def test_immutable_polygon_and_gradient_defaults
    drawing = GPUI::Drawing.new(60, 60)
    points = [[1, 2], [20, 25], [3, 4.5]]
    color = +"#abcdef"
    assert_nil drawing.gradient_polygon(points, from: "#102030", to: color)
    assert_nil drawing.gradient(0, 0, 60, 60, from: "#102030", to: color, angle: 360)
    points.first.clear
    color.clear
    polygon, ramp = drawing.finish.shapes
    assert_equal :gradient_polygon, polygon.fetch(:kind)
    assert_equal [0, 0, 1, :srgb, 0xabcdef], polygon.values_at(:angle, :start, :stop, :space, :to)
    assert_equal [[1, 2], [20, 25], [3, 4.5]], polygon.fetch(:points)
    assert_predicate polygon.fetch(:points), :frozen?
    assert polygon.fetch(:points).all?(&:frozen?)
    assert_predicate polygon, :frozen?
    assert_equal [360, 0, 1, :srgb, 0xabcdef], ramp.values_at(:angle, :start, :stop, :space, :to)
  end

  def test_rejected_values_do_not_change_the_scene
    drawing = GPUI::Drawing.new(20, 20)
    color = "#123456"
    options = { from: color, to: color }
    [{ start: -0.1 }, { start: 0.5, stop: 0.4 }, { stop: 1.001 }, { space: :lab },
     { angle: 361 }, { angle: -1 }, { radius: -1 }, { from: "red" }, { to: "#A" }].each do |bad|
      assert_raises(ArgumentError) { drawing.gradient(0, 0, 20, 20, **options.merge(bad)) }
    end
    assert_raises(TypeError) { drawing.gradient(0, 0, 20, 20, **options, angle: "45") }
    assert_raises(ArgumentError) { drawing.gradient_polygon([[1, 2], [3, 4]], **options) }
    assert_raises(ArgumentError) { drawing.gradient_polygon([[0, 0]] * 4097, **options) }
    assert_raises(ArgumentError) { drawing.gradient_polygon([[0, 0]] * 3, **options, stop: Float::NAN) }
    [-1, 0, 0.0001, 256, Float::INFINITY].each do |size|
      assert_raises(ArgumentError) { drawing.pattern(0, 0, 20, 20, color:, stripe: size) }
      assert_raises(ArgumentError) { drawing.pattern(0, 0, 20, 20, color:, gap: size) }
    end
    [{ blur: -1 }, { spread: Float::NAN }, { opacity: 2 }, { radius: -1 }, { dx: 16_777_217 }].each do |bad|
      assert_raises(ArgumentError) { drawing.shadow(0, 0, 20, 20, color:, **bad) }
    end
    assert_raises(TypeError) { drawing.shadow(0, 0, 20, 20, color:, inset: "true") }
    assert_raises(TypeError) { drawing.rect(0, 0, 20, 20, fill: color, opacity: 1r) }
    assert_raises(ArgumentError) { drawing.rect(0, 0, 20, 20, fill: color, opacity: -0.1) }
    assert_raises(ArgumentError) { drawing.rect(0, 0, 20, 20, fill: color, radius: -1) }
    assert_empty drawing.finish.shapes
  end

  def test_plain_rectangles_retain_the_original_wire_format
    drawing = GPUI::Drawing.new(60, 60)
    drawing.rect(0, 0, 40, 10, fill: "#123456")
    expected = { kind: :rect, x: 0, y: 0, width: 40, height: 10, color: 0x123456 }
    assert_equal [expected], drawing.finish.shapes
  end
end
