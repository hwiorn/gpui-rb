# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

# Compare Ruby options with the style GPUI itself serializes.
class NativeStylePlatformTest < Minitest::Test
  def native(**options)
    JSON.parse(GPUI.test_style(JSON.generate(GPUI.style(**options).pixels)))
  end

  def changed(**options)
    plain = native
    native(**options).reject { |key, value| plain[key] == value }
  end

  # allium:GPUI/StyleCompatibility
  def test_no_option_changes_nothing
    assert_empty changed
  end

  # allium:GPUI/PointerShape
  def test_every_cursor_is_distinct
    shapes = cursors.map { |cursor| changed(cursor:).fetch("mouse_cursor") }
    assert_equal cursors.length, shapes.uniq.length
    assert_equal "IBeam", changed(cursor: :text).fetch("mouse_cursor")
    assert_equal "ResizeUpLeftDownRight", changed(cursor: :resize_up_left_down_right).fetch("mouse_cursor")
  end

  # allium:GPUI/SideStyle
  def test_one_side_overrides_only_itself
    general = native(padding: 8, radius: 6, border: "#112233", border_width: 2)
    { padding_left: %w[padding left], padding_right: %w[padding right], padding_top: %w[padding top], padding_bottom: %w[padding bottom],
      border_width_left: %w[border_widths left], border_width_right: %w[border_widths right],
      border_width_top: %w[border_widths top], border_width_bottom: %w[border_widths bottom],
      radius_top_left: %w[corner_radii top_left], radius_top_right: %w[corner_radii top_right],
      radius_bottom_left: %w[corner_radii bottom_left], radius_bottom_right: %w[corner_radii bottom_right] }.each do |option, (group, side)|
      styled = native(padding: 8, radius: 6, border: "#112233", border_width: 2, option => 5)
      assert_equal [group], styled.keys.reject { |key| styled[key] == general[key] }, option
      assert_equal [side], styled[group].keys.reject { |key| styled[group][key] == general[group][key] }, option
    end
  end

  # allium:GPUI/SideStyle
  def test_a_single_border_side_leaves_the_others_bare
    only = native(border: "#112233", border_width_top: 3).fetch("border_widths")
    bare = native(border: "#112233", border_width: 0).fetch("border_widths")
    assert_equal bare.except("top"), only.except("top")
    refute_equal bare.fetch("top"), only.fetch("top")
    # Widths need a color, as border_width does.
    assert_empty changed(border_width_top: 3)
  end

  # allium:GPUI/FlexibleSpacing
  def test_percentages_and_auto_reach_layout
    width = native(width: "25%").fetch("size").fetch("width")
    auto = native(width: :auto).fetch("size").fetch("width")
    styled = native(margin_left: "25%", margin_right: :auto, padding: "25%")
    assert_equal [width, auto], styled.fetch("margin").values_at("left", "right")
    assert_equal [width], styled.fetch("padding").values.uniq
    assert_equal width, native(left: "25%").fetch("inset").fetch("left")
    assert_raises(ArgumentError) { GPUI.test_style(JSON.generate(padding: "auto")) }
    assert_raises(ArgumentError) { GPUI.test_style(JSON.generate(margin: 65_536)) }
  end

  # allium:GPUI/Placement
  # allium:GPUI/HiddenElement
  def test_layout_choices_reach_native_layout
    assert_equal ["Relative", "Absolute"], [native(left: 1, position: :relative), native(left: 1)].map { |style| style.fetch("position") }
    assert_equal 1.5, changed(aspect_ratio: 1.5).fetch("aspect_ratio")
    assert_equal "Center", changed(align_self: :center).fetch("align_self")
    assert_equal "SpaceEvenly", changed(align_content: :evenly).fetch("align_content")
    assert_equal ["ColumnReverse", "WrapReverse"], changed(reverse: true, wrap: :reverse).values_at("flex_direction", "flex_wrap")
    assert_equal [["Hidden", nil], [nil, "Hidden"]], [{ overflow_x: :hidden }, { overflow_y: :hidden }].map { |one| native(**one).fetch("overflow").values_at("x", "y") }
    assert_equal "Hidden", changed(visible: false).fetch("visibility")
    assert_equal "Dashed", changed(border_style: :dashed).fetch("border_style")
    gap = native(gap_x: 4, gap_y: 9).fetch("gap")
    refute_equal gap.fetch("width"), gap.fetch("height")
    assert_includes changed(scrollbar_width: 7).keys, "scrollbar_width"
  end

  # allium:GPUI/FontStyle
  # allium:GPUI/TextDecoration
  # allium:GPUI/TruncationSide
  def test_text_choices_reach_native_text
    weights = %i[thin extra_light light normal medium semibold bold extra_bold black].map { |weight| text(weight:).fetch("font_weight") }
    assert_equal [100, 200, 300, 400, 500, 600, 700, 800, 900], weights
    assert_equal %w[Italic Normal], [true, false].map { |italic| text(italic:).fetch("font_style") }
    features = text(font_features: { liga: false, ss01: 1 }).fetch("font_features")
    assert_equal({ "liga" => 0, "ss01" => 1 }, features.to_h { |tag, value| [tag, value.is_a?(Integer) ? value : (value ? 1 : 0)] })
    assert_includes text(font_fallbacks: ["Noto Sans KR"]).fetch("font_fallbacks").to_s, "Noto Sans KR"
    refute_nil text(text_background: "#102030").fetch("background_color")
    wavy = text(decoration: :underline, decoration_style: :wavy, decoration_width: 3, decoration_color: "#ff0000").fetch("underline")
    plain = text(decoration: :underline).fetch("underline")
    assert_equal [true, false, nil], [wavy.fetch("wavy"), plain.fetch("wavy"), plain.fetch("color")]
    refute_nil wavy.fetch("color")
    refute_equal plain.fetch("thickness"), wavy.fetch("thickness")
    assert_nil native(decoration_width: 3)["text"]
    refute_nil text(decoration: :strikethrough, decoration_color: "#ff0000").fetch("strikethrough").fetch("color")
    kinds = [true, :end, :start, :middle].map { |truncate| text(truncate:).fetch("text_overflow").keys.first }
    assert_equal %w[Truncate Truncate TruncateStart TruncateMiddle], kinds
  end

  # allium:GPUI/FontStyle
  def test_rich_text_inherits_the_weight_and_slant
    span = ->(ui, **options) { ui.rich_text(size: 20, **options) { |line| line.span("x") } }
    plain, styled, inherited, slanted, marked = [
      ->(ui) { span.call(ui) },
      ->(ui) { span.call(ui, style: GPUI.style(weight: :bold)) },
      ->(ui) { ui.div(style: GPUI.style(weight: :bold)) { |box| span.call(box) } },
      ->(ui) { span.call(ui, style: GPUI.style(italic: true)) },
      ->(ui) { ui.rich_text(size: 20, style: GPUI.style(weight: :bold)) { |line| line.span("x", weight: :light) } }
    ].map { |view| glyphs(&view).first.fetch("box")[2] }
    assert_equal [20, 28, 28, 56, 12], [plain, styled, inherited, slanted, marked].map(&:round)
  end

  # allium:GPUI/FontStyle
  def test_every_rich_text_mode_uses_the_paragraph_style
    widths = %i[default runs highlights].map do |mode|
      glyphs do |ui|
        ui.rich_text_layout(id: "one", mode:, size: 20, style: GPUI.style(weight: :bold, italic: true), on_layout: ->(_) {}) { |line| line.span("x") }
      end.first.fetch("box")[2].round
    end
    assert_equal [68, 68, 68], widths
  end

  # allium:GPUI/FontStyle
  def test_a_plain_label_inherits_the_weight
    view = ->(weight) { glyphs { |ui| ui.div(style: GPUI.style(weight: :bold)) { |box| box.text("x", size: 20, weight:) } }.first.fetch("box")[2].round }
    assert_equal [28, 36], [view.call(:normal), view.call(:black)]
  end

  # allium:GPUI/Placement
  def test_scroll_areas_use_the_style_gap
    step = lambda do |**options|
      tops = glyphs { |ui| ui.scroll(width: 100, height: 200, gap: 2, **options) { |area| 2.times { area.text("x", size: 20) } } }.map { |glyph| glyph.fetch("box")[1] }
      tops.last - tops.first
    end
    # Boxes are in device pixels, two for each logical pixel.
    plain = step.call
    assert_in_delta 36, step.call(style: GPUI.style(gap_y: 20)) - plain, 1.1
    assert_in_delta 36, step.call(style: GPUI.style(gap_y: 20), handle: GPUI::ScrollHandle.new) - plain, 1.1
  end

  # allium:GPUI/Placement
  def test_reverse_flips_real_containers
    %i[row column div].each do |kind|
      order = [false, true].map do |reverse|
        options = kind == :div ? { display: :row } : {}
        glyphs { |ui| ui.public_send(kind, style: GPUI.style(reverse:), **options) { |box| [20, 30].each { |size| box.text("x", size:) } } }
          .sort_by { |glyph| kind == :column ? glyph.fetch("box")[1] : glyph.fetch("box")[0] }.map { |glyph| glyph.fetch("box")[2].round }
      end
      assert_equal [[20, 30], [30, 20]], order, kind
    end
  end

  # allium:GPUI/SideStyle
  def test_solid_replaces_dashed
    assert_equal "Solid", native(border_style: :solid).fetch("border_style")
  end

  private

  def glyphs(&view)
    app = GPUI::Windows.new
    app.window(size: [400, 300], &view)
    GPUI.instance_variable_set(:@windows, app)
    JSON.parse(GPUI.test_draw_labels(app.frames)).first.fetch("glyphs")
  ensure
    app&.shutdown
    GPUI.instance_variable_set(:@windows, nil)
    error = GPUI.instance_variable_get(:@callback_error)
    GPUI.instance_variable_set(:@callback_error, nil)
    raise error if error
  end

  def text(**options) = native(**options).fetch("text")

  def cursors
    %i[arrow text crosshair closed_hand open_hand pointing_hand resize_left resize_right resize_left_right resize_up resize_down
       resize_up_down resize_up_left_down_right resize_up_right_down_left resize_column resize_row vertical_text not_allowed
       drag_link drag_copy context_menu]
  end
end
