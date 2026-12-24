# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"
require "digest"
require "zlib"

class NativeDetailsPlatformTest < Minitest::Test
  # allium:GPUI/StrokeShape
  def test_stroke_shapes_change_the_native_outline
    corner = [[10, 40], [25, 10], [40, 40]]
    plain = outline { |pen| pen.polyline(corner, color: "#112233", width: 8) }
    explicit = outline { |pen| pen.polyline(corner, color: "#112233", width: 8, cap: :butt, join: :miter, miter_limit: 4) }
    assert_equal plain, explicit
    variants = [{ cap: :round }, { cap: :square }, { join: :round }, { join: :bevel }, { miter_limit: 1 }].map do |options|
      outline { |pen| pen.polyline(corner, color: "#112233", width: 8, **options) }
    end
    assert_equal variants.length - 1, (variants - [plain]).uniq.length, "a miter limit of 1 bevels, the others differ"
    assert_equal variants[3], variants[4]
    line = [nil, :round].map { |cap| outline { |pen| pen.line(10, 10, 40, 40, color: "#112233", width: 8, cap:) } }
    path = [nil, :round].map { |cap| outline { |pen| pen.path(stroke: "#112233", width: 8, cap:) { |shape| shape.move_to(10, 10); shape.line_to(40, 40) } } }
    refute_equal(*line)
    refute_equal(*path)
    corners = [{}, { join: :round }, { join: :bevel }, { miter_limit: 1 }].map do |options|
      outline { |pen| pen.path(stroke: "#112233", width: 8, **options) { |shape| shape.move_to(10, 40); shape.line_to(25, 10); shape.line_to(40, 40) } }
    end
    assert_equal 3, corners.uniq.length
    assert_equal corners[2], corners[3]
  end

  # allium:GPUI/FillRule
  def test_fill_rules_change_overlaps
    # A five-pointed star overlaps itself in the middle.
    star = [[25, 2], [39, 45], [3, 18], [47, 18], [11, 45]]
    polygon = [nil, :even_odd, :non_zero].map { |fill_rule| outline { |pen| pen.polygon(star, fill: "#112233", fill_rule:) } }
    assert_equal polygon[0], polygon[1]
    refute_equal polygon[0], polygon[2]
    draw = ->(shape) { star.each_with_index { |(x, y), index| index.zero? ? shape.move_to(x, y) : shape.line_to(x, y) }; shape.close }
    path = [nil, :non_zero].map { |fill_rule| outline { |pen| pen.path(fill: "#112233", fill_rule:, &draw) } }
    ramp = [nil, :non_zero].map { |fill_rule| outline { |pen| pen.gradient_path(from: "#112233", to: "#445566", fill_rule:, &draw) } }
    fan = [nil, :non_zero].map { |fill_rule| outline { |pen| pen.gradient_polygon(star, from: "#112233", to: "#445566", fill_rule:) } }
    refute_equal(*path)
    refute_equal(*ramp)
    refute_equal(*fan)
  end

  # allium:GPUI/ClickDetails
  # allium:GPUI/WheelStage
  def test_click_and_wheel_details_reach_ruby
    seen = []
    note = ->(event) { seen << [event.kind, event.click_count, event.first_mouse, event.stage] }
    steps = [["down", "left", 20, 20], ["up", "left", 20, 20], ["double", "left", 20, 20], ["up", "left", 20, 20], ["scroll end", "left", 20, 20]]
    expected = [[:press, 1, false, nil], [:release, 1, false, nil], [:press, 2, true, nil], [:release, 1, false, nil], [:wheel, 0, false, :ended]]
    with_window(->(ui) { ui.interactive(on_press: note, on_release: note, on_wheel: note, style: GPUI.style(width: 80, height: 80)) { |area| area.text("x") } }) do |frames|
      GPUI.test_mouse_trace(frames, JSON.generate(steps))
    end
    assert_equal expected, seen
    seen.clear
    with_window(lambda { |ui|
      ui.event_scope(key: :one, on_event: note, bubble: %i[press release wheel], style: GPUI.style(width: 80, height: 80)) { |area| area.text("x") }
    }) { |frames| GPUI.test_mouse_trace(frames, JSON.generate(steps)) }
    assert_equal expected, seen
  end

  # allium:GPUI/ClickDetails
  def test_outside_presses_count_their_clicks
    seen = []
    view = lambda do |ui|
      ui.event_scope(key: :one, on_event: ->(event) { seen << [event.kind, event.click_count] }, bubble: [:press], capture: %i[press_out release_out],
                     style: GPUI.style(width: 40, height: 40)) { |area| area.text("x") }
    end
    with_window(view) { |frames| GPUI.test_mouse_trace(frames, JSON.generate([["double", "left", 200, 200], ["up", "left", 200, 200]])) }
    assert_equal [[:press_out, 2], [:release_out, 1]], seen
  end

  # allium:GPUI/PointerCapture
  def test_a_capturing_surface_keeps_the_drag
    [true, false].each do |capture|
      seen = []
      other = []
      note = ->(event) { seen << [event.kind, event.x.round, event.y.round] }
      view = lambda do |ui|
        ui.interactive(on_press: note, on_move: note, on_release: note, capture:, style: GPUI.style(width: 40, height: 40)) { |area| area.text("x") }
        ui.interactive(on_move: ->(event) { other << event.kind }, on_release: ->(event) { other << event.kind }, style: GPUI.style(width: 400, height: 200)) { |area| area.text("y") }
      end
      steps = [["down", "left", 10, 10], ["move", "left", 20, 20], ["move", "left", 90, 120], ["up", "left", 90, 130], ["hover", "left", 90, 131]]
      with_window(view) { |frames| GPUI.test_mouse_trace(frames, JSON.generate(steps)) }
      inside = [[:press, 10, 10], [:move, 20, 20]]
      assert_equal capture ? inside + [[:move, 90, 120], [:release, 90, 130]] : inside, seen
      assert_equal capture ? [:move] : %i[move release move], other
    end
  end

  # allium:GPUI/PointerCapture
  def test_a_captured_drag_ignores_nested_surfaces
    seen = []
    inner = []
    view = lambda do |ui|
      note = ->(event) { seen << event.kind }
      ui.interactive(capture: true, on_press: note, on_move: note, on_release: note, style: GPUI.style(width: 200, height: 200)) do |area|
        area.interactive(on_move: ->(event) { inner << event.kind }, style: GPUI.style(width: 100, height: 100)) { |child| child.text("x") }
      end
    end
    steps = [["down", "left", 150, 150], ["move", "left", 50, 50], ["up", "left", 50, 50]]
    with_window(view) { |frames| GPUI.test_mouse_trace(frames, JSON.generate(steps)) }
    assert_equal [%i[press move release], []], [seen, inner]
  end

  # allium:GPUI/PointerCapture
  def test_a_captured_drag_survives_clipping
    seen = []
    view = lambda do |ui|
      note = ->(event) { seen << event.kind }
      ui.scroll(width: 100, height: 100) do |area|
        area.interactive(capture: true, on_press: note, on_move: note, on_release: note, style: GPUI.style(width: 80, height: 400, flex_shrink: 0)) { |box| box.text("x") }
      end
    end
    steps = [["down", "left", 10, 10], ["move", "left", 10, 200], ["up", "left", 10, 200]]
    with_window(view) { |frames| GPUI.test_mouse_trace(frames, JSON.generate(steps)) }
    assert_equal %i[press move release], seen
  end

  PIXEL = "GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xFF\xFF\xFF!\xF9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;".b

  # allium:GPUI/CanvasImage
  def test_canvas_images_are_painted
    count = ->(&pen) { draw { |ui| ui.canvas(width: 50, height: 50, &pen) }.fetch("color_sprites") }
    assert_equal 0, count.call { |pen| pen.rect(0, 0, 5, 5, fill: "#112233") }
    assert_equal 2, count.call { |pen| pen.image(0, 0, 20, 20, PIXEL); pen.image(20, 20, 20, 20, PIXEL, opacity: 0.5, radius: 4) }
    # The header is valid, but the pixels are missing: nothing is drawn, and the rest is.
    _, reported = capture_subprocess_io do
      assert_equal 1, count.call { |pen| pen.image(0, 0, 5, 5, PIXEL.byteslice(0, 13) + ";".b); pen.image(0, 0, 5, 5, PIXEL) }
    end
    assert_includes reported, "GPUI canvas image"
  end

  # allium:GPUI/CanvasImage
  # allium:GPUI/CanvasClip
  def test_canvas_images_keep_their_box_corners_and_clip
    plain, round = draw do |ui|
      ui.canvas(width: 50, height: 50) do |pen|
        pen.image(5, 6, 20, 10, PIXEL)
        pen.clip(10, 10, 10, 10) { |inner| inner.image(5, 5, 30, 30, PIXEL, radius: 4, grayscale: true) }
      end
    end.fetch("pictures")
    # Two device pixels for each logical pixel.
    assert_equal [[10, 12, 40, 20], 0, false], plain.values_at("box", "radius", "grayscale")
    assert_equal [[10, 10, 60, 60], 8, true, [20, 20, 20, 20]], round.values_at("box", "radius", "grayscale", "clip")
  end

  # allium:GPUI/CanvasImage
  def test_canvas_images_are_faded_and_reused
    red = png(1, 1, "\xFF\x00\x00\xFF".b, 6)
    opaque, half, again, first = GPUI.test_canvas_images([[red, 1.0], [red, 0.5], [red, 0.5], [red, 1.0]], true)
    assert_equal [0, 0, 255, 255], opaque.last
    assert_equal [0, 0, 255, 128], half.last
    assert_equal [half, opaque], [again, first]
    assert_nil GPUI.test_canvas_images([[red[0, 60], 1.0]], true).first
  end

  # allium:GPUI/CanvasImage
  def test_visible_images_stay_decoded_above_the_budget
    large = [0, 9].map { |shade| png(3000, 3000, shade.chr.b * 3000, 0) }
    seen = GPUI.test_canvas_images([*large, "", *large].map { |hex| [hex, 1.0] }, true)
    assert_equal seen.first(2).map(&:first), seen.last(2).map(&:first)
  end

  # allium:GPUI/CanvasImage
  def test_canvases_in_lazy_content_reuse_their_images
    large = [1, 7].map { |shade| [png(3000, 3000, shade.chr.b * 3000, 0)].pack("H*") }
    row = ->(ui, index) { ui.canvas(width: 20, height: 20) { |pen| pen.image(0, 0, 20, 20, large[index]) } }
    views = {
      list: ->(ui) { ui.list(count: 2, height: 100) { |item, index| row.call(item, index) } },
      uniform_list: ->(ui) { ui.uniform_list(count: 2, height: 100) { |item, index| row.call(item, index) } },
      container_query: ->(ui) { ui.container_query(width: 100, height: 100) { |box, *| 2.times { |index| row.call(box, index) } } }
    }
    views.each do |kind, view|
      steps = [["hover", "left", 200, 200], ["hover", "left", 210, 210]]
      first, second = with_window(view) { |frames| JSON.parse(GPUI.test_mouse_trace(frames, JSON.generate(steps))) }.map { |draw| draw.fetch("tiles") }
      assert_equal 2, first.uniq.length, kind
      assert_equal first, second, kind
    end
  end

  # allium:GPUI/CanvasImage
  def test_images_of_a_window_that_does_not_draw_stay_in_the_budget
    # A hidden window still receives updates, but no draw follows them.
    large = [3, 6].map { |shade| png(3000, 3000, shade.chr.b * 3000, 0) }
    first, _, again = GPUI.test_canvas_images([*large, large.first].map { |hex| [hex, 1.0] }, false).map(&:first)
    refute_equal first, again
    blue = png(1, 1, "\x00\x00\xFF\xFF".b, 6)
    shades = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.1].map { |opacity| [blue, opacity] }
    copies = GPUI.test_canvas_images(shades, false).map(&:first)
    refute_equal copies.first, copies.last
  end

  # allium:GPUI/ClickEvents
  def test_a_click_carries_its_count_and_modifiers
    seen = []
    view = ->(ui) { ui.button("Save", style: GPUI.style(width: 80, height: 40)) { |click| seen << [click.click_count, click.shift, click.alt] } }
    with_window(view) { |frames| GPUI.test_mouse_trace(frames, JSON.generate([["double", "left", 10, 10], ["shift double up", "left", 10, 10]])) }
    assert_equal [[2, true, false]], seen
  end

  # allium:GPUI/CanvasClip
  def test_canvas_clips_cut_only_their_shapes
    count = ->(&pen) { draw { |ui| ui.canvas(width: 50, height: 50, &pen) }.fetch("quads") }
    square = ->(pen, at) { pen.rect(at, at, 5, 5, fill: "#112233") }
    none = count.call { |pen| pen.image(0, 0, 1, 1, PIXEL) }
    assert_equal none + 2, count.call { |pen| square.call(pen, 0); square.call(pen, 30) }
    assert_equal none + 1, count.call { |pen| pen.clip(0, 0, 10, 10) { |inner| square.call(inner, 0); square.call(inner, 30) } }
    assert_equal none + 1, count.call { |pen| pen.clip(0, 0, 10, 10) { |inner| square.call(inner, 30) }; square.call(pen, 30) }
    nested = count.call { |pen| pen.clip(0, 0, 10, 10) { |outer| outer.clip(0, 0, 40, 40) { |inner| square.call(inner, 30) } } }
    assert_equal none, nested, "an inner box cannot widen the outer one"
  end

  # allium:GPUI/ClickEvents
  def test_a_mouse_click_reports_itself
    seen = []
    note = ->(click) { seen << [click.click_count, click.keyboard] }
    [->(ui) { ui.button("Save", style: GPUI.style(width: 80, height: 40), &note) },
     ->(ui) { ui.div(style: GPUI.style(width: 80, height: 40), on_click: note) { |box| box.text("x") } }].each do |view|
      with_window(view) { |frames| GPUI.test_mouse_trace(frames, JSON.generate([["down", "left", 10, 10], ["up", "left", 10, 10]])) }
    end
    assert_equal [[1, false], [1, false]], seen
  end

  # allium:GPUI/GridMinimum
  def test_grid_tracks_keep_their_content
    column = lambda do |minimum|
      style = GPUI.style(width: 100, grid_column_min: minimum)
      draw { |ui| ui.grid(columns: 2, style:) { |grid| ["wwwwwwwwww", "x"].each { |text| grid.text(text, size: 20, style: GPUI.style(white_space: :nowrap)) } } }
        .fetch("glyphs").last.fetch("box")[0]
    end
    even = column.call(nil)
    assert_in_delta even, column.call(:zero), 0.6
    assert_operator column.call(:min_content), :>, even
    assert_operator column.call(:max_content), :>, even
    row = lambda do |minimum|
      style = GPUI.style(height: 20, grid_row_min: minimum)
      draw { |ui| ui.grid(columns: 1, rows: 2, style:) { |grid| 2.times { grid.text("x", size: 30) } } }.fetch("glyphs").last.fetch("box")[1]
    end
    assert_in_delta row.call(nil), row.call(:zero), 0.6
    assert_operator row.call(:min_content), :>, row.call(nil)
  end

  private

  def png(width, height, row, color)
    chunk = ->(name, data) { [data.bytesize].pack("N") + name + data + [Zlib.crc32(name + data)].pack("N") }
    pixels = Zlib::Deflate.deflate(("\0".b + row) * height)
    header = [width, height, 8, color, 0, 0, 0].pack("NNC5")
    ("\x89PNG\r\n\x1A\n".b + chunk.call("IHDR".b, header) + chunk.call("IDAT".b, pixels) + chunk.call("IEND".b, "".b)).unpack1("H*")
  end

  # A digest keeps failure messages short.
  def outline(&) = Digest::SHA256.hexdigest(draw { |ui| ui.canvas(width: 50, height: 50, &) }.fetch("outlines").join)[0, 12]

  def draw(&view)
    with_window(view) { |frames| JSON.parse(GPUI.test_draw_labels(frames)).first }
  end

  def with_window(view)
    app = GPUI::Windows.new
    app.window(size: [400, 300], &view)
    GPUI.instance_variable_set(:@windows, app)
    yield app.frames
  ensure
    app&.shutdown
    GPUI.instance_variable_set(:@windows, nil)
    error = GPUI.instance_variable_get(:@callback_error)
    GPUI.instance_variable_set(:@callback_error, nil)
    raise error if error
  end
end
