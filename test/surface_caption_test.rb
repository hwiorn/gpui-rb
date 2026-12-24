# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class SurfaceCaptionTest < Minitest::Test
  INK = "#202124"
  TRI = [[1, 2], [3, 4], [8, 1]].freeze

  def setup
    @draw = GPUI::Drawing.new(150, 100)
  end

  # allium:GPUI/NativeCaption
  def test_clipped_label_does_not_change_the_neighbor
    @draw.text(0, 0, "A long caption", color: INK, width: 24, opacity: 0.5)
    @draw.text(24, 0, "B", color: INK)
    a, b = @draw.finish.shapes
    assert_equal [24, :clip, :left, 0.5], a.values_at(:width, :overflow, :align, :opacity)
    refute b.key?(:width)
    refute b.key?(:overflow)
  end

  # allium:GPUI/NativeCaption
  def test_right_alignment_and_centered_ellipsis
    @draw.text(0, 0, "Price", color: INK, width: 25, align: :right, overflow: :visible)
    @draw.text(0, 16, "Volume", color: INK, width: 25, align: :center, overflow: :ellipsis)
    assert_equal [[:right, :visible], [:center, :ellipsis]], @draw.finish.shapes.map { |s| s.values_at(:align, :overflow) }
  end

  # allium:GPUI/NativeCaption
  def test_invalid_label_bounds
    [{ width: 0 }, { width: 1e-100 }, { width: Float::INFINITY }, { width: 32, align: :top },
     { overflow: :clip }, { align: :center }, { width: 16, overflow: :wrap }].each do |options|
      assert_raises(ArgumentError) { @draw.text(1, 1, "Test", color: INK, **options) }
    end
    assert_empty @draw.finish.shapes
  end

  # allium:GPUI/NativeCaption
  def test_invalid_opacity_is_atomic_on_each_shape
    [[:rect, [1, 2, 3, 4], { fill: INK }], [:line, [1, 2, 3, 4], { color: INK }],
     [:pattern, [1, 2, 3, 4], { color: INK }], [:shadow, [1, 2, 3, 4], { color: INK }],
     [:gradient, [1, 2, 3, 4], { from: INK, to: INK }], [:gradient_polygon, [TRI], { from: INK, to: INK }],
     [:polygon, [TRI], { fill: INK }], [:circle, [1, 2, 3], { fill: INK }],
     [:polyline, [TRI], { color: INK }], [:text, [1, 2, "A"], { color: INK }]].each do |kind, args, opts|
      [-0.01, 1.1, Float::NAN].each do |value|
        assert_raises(ArgumentError) { @draw.public_send(kind, *args, **opts, opacity: value) }
      end
      @draw.public_send(kind, *args, **opts, opacity: 0.25)
    end
    assert_equal [0.25] * 10, @draw.finish.shapes.map { |s| s[:opacity] }
  end

  # allium:GPUI/NativeCaption
  def test_gradient_endpoint_opacities
    @draw.gradient(0, 0, 10, 10, from: INK, to: INK, from_opacity: 0, to_opacity: 0.7, opacity: 0.4)
    assert_raises(ArgumentError) { @draw.gradient_polygon(TRI, from: INK, to: INK, to_opacity: -1) }
    assert_equal [0, 0.7, 0.4], @draw.finish.shapes.first.values_at(:from_opacity, :to_opacity, :opacity)
  end
end
