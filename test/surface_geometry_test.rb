# frozen_string_literal: true
# allium:GPUI/NativeDimensions

require "gpui"
require "minitest/autorun"

class SurfaceGeometryTest < Minitest::Test
  def test_relative_size_preserves_percentages_auto_and_existing_pixels
    width = +"37.5%"
    style = GPUI.style(width:, height: :auto, min_width: "0%", max_width: "100%",
                       min_height: :auto, max_height: 120, right: 10, bottom: -3)
    width.clear
    assert_equal "37.5%", style.width
    assert_predicate style.width, :frozen?
    assert_equal :auto, style.height
    assert_equal({ "width" => "37.5%", "height" => "auto", "min_width" => "0%", "max_width" => "100%",
                   "min_height" => "auto", "max_height" => 120, "right" => 10, "bottom" => -3 }, wire(style))
    assert_equal({ "width" => 72, "height" => 18, "left" => -10 }, wire(GPUI.style(width: 72, height: 18, left: -10)))
    assert_empty GPUI.style.pixels
  end

  def test_flex_shrink_and_margin_overrides_merge_without_losing_zero
    base = GPUI.style(margin: 12, margin_x: 5, margin_top: -2, flex_basis: "25%", flex_shrink: 0.5, grow: 2)
    style = base.merge(GPUI.style(margin_left: 0, margin_right: 9, margin_bottom: 1,
                                  margin_y: 4, flex_shrink: 0, flex_basis: :auto))
    assert_equal [12, 5, 4, 0, 9, -2, 1, "auto", 0, 2],
                 wire(style).values_at(*%w[margin margin_x margin_y margin_left margin_right margin_top margin_bottom
                                            flex_basis flex_shrink grow])
    assert_equal ["25%", 0.5], [base.flex_basis, base.flex_shrink]
  end

  def test_typography_can_override_whitespace_and_line_height
    style = GPUI.style(font_size: 18, line_height: 26, white_space: :nowrap, text_align: :right)
    assert_equal [18, 26, "nowrap", "right"], wire(style).values_at(*%w[font_size line_height white_space text_align])
    assert_equal :normal, style.merge(GPUI.style(white_space: :normal)).white_space
  end

  def test_implicit_text_size_is_distinct_from_an_explicit_fourteen_pixels
    session = GPUI::Session.new do |ui|
      ui.div(style: GPUI.style(font_size: 28, white_space: :nowrap)) do |parent|
        parent.text("Inherited")
        parent.text("Fixed", size: 14)
      end
    end
    inherited, fixed = JSON.parse(session.snapshot).dig("children", 0, "children")
    assert_equal 14, inherited.fetch("size")
    assert inherited.fetch("inherit_size")
    refute fixed.fetch("inherit_size")
    assert_equal 14, fixed.fetch("size")
  ensure
    session&.close
  end

  def test_invalid_lengths_are_rejected_before_native_rendering
    invalid = ["", "50", "auto", "-1%", "101%", "10.%", "1e1%", "50% ", "100.01%", "NaN%", "1\xff%".b,
               :full, 0.25, Float::NAN, -1, 65_536, false]
    %i[width height min_width min_height max_width max_height flex_basis].each do |key|
      invalid.each { |length| assert_raises(ArgumentError, "#{key}: #{length.inspect}") { GPUI.style(key => length) } }
    end
    %i[right bottom margin margin_x margin_y margin_top margin_left margin_bottom margin_right].each do |key|
      [-65_536, 65_536, 1.25, "5px"].each { |bad| assert_raises(ArgumentError) { GPUI.style(key => bad) } }
    end
    [-1, 65_536, Float::NAN, Float::INFINITY, "1"].each do |n|
      assert_raises(ArgumentError) { GPUI.style(flex_shrink: n) }
    end
    %i[line_height font_size].each do |key|
      [0, 65_536, -1, :auto, "16", 1.5].each { |bad| assert_raises(ArgumentError) { GPUI.style(key => bad) } }
    end
    assert_raises(ArgumentError) { GPUI.style(white_space: :none) }
    assert_raises(ArgumentError) { GPUI.style(min_width: "50%", max_width: "9%") }
    assert_raises(ArgumentError) { GPUI.style(min_height: 12, max_height: 10) }
    assert_equal 30, GPUI.style(min_width: "50%", max_width: 30).max_width
  end

  # allium:GPUI/NativeDimensions
  def test_animation_keyframes_reject_relative_sizes_before_encoding
    timing = GPUI::Animation.new(duration_ms: 100)
    snapshot = lambda do |from, to|
      session = GPUI::Session.new do |ui|
        ui.with_animation(key: "grow", animation: timing, from: GPUI.style(**from), to: GPUI.style(**to)) { |body| body.text("x") }
      end
      session.snapshot
    end
    assert_includes snapshot.call({ width: 10 }, { width: 50 }), '"width":50'
    [[{ width: "10%" }, { width: "50%" }], [{ width: 10 }, { width: "50%" }], [{ height: :auto }, { height: 50 }]].each do |from, to|
      error = assert_raises(ArgumentError, from.inspect) { snapshot.call(from, to) }
      assert_match(/pixel sizes/, error.message)
    end
  end

  private

  def wire(style)
    session = GPUI::Session.new { |ui| ui.div(style:) }
    JSON.parse(session.snapshot).dig("children", 0, "style")
  ensure
    session&.close
  end
end
