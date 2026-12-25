# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class CanvasPaintingTest < Minitest::Test
  MARK = '<svg viewBox="0 0 10 10"><path d="M0 0h10v10z"/></svg>'

  def shapes
    pen = GPUI::Drawing.new(40, 40)
    yield pen
    pen.finish.shapes
  end

  def rejects(error = ArgumentError, &draw) = assert_raises(error) { shapes(&draw) }

  # allium:GPUI/CanvasBorder
  def test_boxes_can_have_a_border
    framed, sides, plain = shapes do |pen|
      pen.rect(0, 0, 9, 9, border_width: 2, border_color: "#0000ff", border_style: :dashed)
      pen.rect(0, 0, 9, 9, fill: "#ffffff", border_width: [1, 0, 2.5, 0], border_color: "#0000ff")
      pen.rect(0, 0, 9, 9, fill: "#ffffff")
    end
    assert_equal({ kind: :rect, x: 0, y: 0, width: 9, height: 9, border: { widths: [2, 2, 2, 2], color: 255, dashed: true } }, framed)
    assert_equal({ widths: [1, 0, 2.5, 0], color: 255, dashed: false }, sides.fetch(:border))
    refute plain.key?(:border)
    rejects { |pen| pen.rect(0, 0, 9, 9) }
    rejects { |pen| pen.rect(0, 0, 9, 9, border_width: 1) }
    rejects { |pen| pen.rect(0, 0, 9, 9, fill: "#ffffff", border_color: "#0000ff") }
    rejects { |pen| pen.rect(0, 0, 9, 9, fill: "#ffffff", border_style: :dashed) }
    rejects { |pen| pen.rect(0, 0, 9, 9, border_width: 1, border_color: "#0000ff", border_style: :dotted) }
    [-1, [1, 2], [1, 1, 1, -1], [0, 0, 0, 0], 0].each do |width|
      rejects { |pen| pen.rect(0, 0, 9, 9, fill: "#ffffff", border_width: width, border_color: "#0000ff") }
    end
    rejects(TypeError) { |pen| pen.rect(0, 0, 9, 9, border_width: "1", border_color: "#0000ff") }
  end

  # allium:GPUI/CanvasTextDecoration
  def test_labels_can_be_decorated
    plain, under, through = shapes do |pen|
      pen.text(0, 0, "a", color: "#ffffff")
      pen.text(0, 0, "a", color: "#ffffff", decoration: :underline, decoration_style: :wavy, decoration_color: "#ff0000", decoration_width: 2)
      pen.text(0, 0, "a", color: "#ffffff", decoration: :strikethrough)
    end
    refute plain.key?(:decoration)
    assert_equal({ line: :underline, width: 2, wavy: true, color: 0xff0000 }, under.fetch(:decoration))
    assert_equal({ line: :strikethrough, width: 1, wavy: false }, through.fetch(:decoration))
    [{ decoration: :overline }, { decoration_width: 2 }, { decoration_color: "#ff0000" }, { decoration_style: :wavy },
     { decoration: :strikethrough, decoration_style: :wavy }, { decoration: :underline, decoration_style: :dotted },
     { decoration: :underline, decoration_width: 0 }].each do |options|
      rejects { |pen| pen.text(0, 0, "a", color: "#ffffff", **options) }
    end
  end

  # allium:GPUI/CanvasUnderline
  def test_underlines_need_no_text
    line = shapes { |pen| pen.underline(1, 2, 30, color: "#0000ff", thickness: 2, wavy: true, opacity: 0.5) }.first
    assert_equal({ kind: :underline, x: 1, y: 2, width: 30, thickness: 2, wavy: true, color: 255, opacity: 0.5 }, line)
    rejects { |pen| pen.underline(1, 2, 0, color: "#0000ff") }
    rejects { |pen| pen.underline(1, 2, 3, color: "#0000ff", thickness: 0) }
    rejects(TypeError) { |pen| pen.underline(1, 2, 3, color: "#0000ff", wavy: nil) }
  end

  # allium:GPUI/CanvasSvg
  def test_svg_source_is_a_shape
    source = MARK.dup
    turned, plain = shapes do |pen|
      pen.svg(1, 2, 10, 20, source, color: "#0000ff", rotation: -90, opacity: 0.5)
      pen.svg(1, 2, 10, 20, source, color: "#0000ff")
    end
    # A square mark in a tall box is centered.
    assert_equal({ kind: :svg, x: 1, y: 7.0, width: 10, height: 10.0, source: MARK, rotation: -90, opacity: 0.5, color: 255 }, turned)
    refute plain.key?(:rotation)
    assert_equal MARK, source, "the caller keeps its String"
    refute source.frozen?
    rejects { |pen| pen.svg(0, 0, 5, 5, "<svg><script/></svg>", color: "#0000ff") }
    rejects { |pen| pen.svg(0, 0, 5, 5, MARK, color: "#0000ff", rotation: 361) }
    rejects { |pen| pen.svg(0, 0, 0, 5, MARK, color: "#0000ff") }
    rejects(TypeError) { |pen| pen.svg(0, 0, 5, 5, nil, color: "#0000ff") }
  end

  # allium:GPUI/CanvasSvg
  def test_svgs_keep_their_proportions
    place = ->(source) { shapes { |pen| pen.svg(0, 0, 20, 20, source, color: "#0000ff") }.first.values_at(:x, :y, :width, :height) }
    body = '<path d="M0 0h1v1z"/></svg>'
    assert_equal [9, 0, 2, 20], place.call(%(<svg viewBox="0 0 10 100">#{body}))
    assert_equal [0, 9, 20, 2], place.call(%(<svg viewBox="0,0,100,10">#{body}))
    assert_equal [0, 5, 20, 10], place.call(%(<svg width="40px" height="20" viewBox="0 0 10 10">#{body})), "the size wins over the view box"
  end

  # allium:GPUI/CanvasLayer
  def test_layers_hold_their_shapes
    layer, after = shapes do |pen|
      pen.layer { |inner| inner.circle(5, 5, 2, fill: "#112233") }
      pen.rect(0, 0, 5, 5, fill: "#112233")
    end
    assert_equal %i[layer rect], [layer, after].map { |shape| shape.fetch(:kind) }
    assert_equal [:circle], layer.fetch(:shapes).map { |shape| shape.fetch(:kind) }
    rejects(&:layer)
    deep = ->(pen, left) { left.zero? ? pen.circle(1, 1, 1, fill: "#112233") : pen.layer { |inner| inner.clip(0, 0, 5, 5) { |box| deep.call(box, left - 1) } } }
    shapes { |pen| deep.call(pen, 8) }
    rejects { |pen| deep.call(pen, 9) }
  end
end
