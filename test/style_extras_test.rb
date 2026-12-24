# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class StyleExtrasTest < Minitest::Test
  # allium:GPUI/StyleCompatibility
  def test_unused_options_stay_off_the_wire
    assert_equal({ padding: 4 }, GPUI.style(padding: 4).pixels)
  end

  # allium:GPUI/PointerShape
  # allium:GPUI/SideStyle
  # allium:GPUI/Placement
  # allium:GPUI/HiddenElement
  def test_options_reach_the_wire_unchanged
    options = {
      cursor: :resize_left_right, padding_left: 1, padding_right: "5%", padding_top: 0, padding_bottom: 3,
      border_width_left: 2, border_width_right: 0, border_width_top: 1, border_width_bottom: 4, border_style: :dashed,
      radius_top_left: 1, radius_top_right: 2, radius_bottom_left: 3, radius_bottom_right: 4,
      position: :relative, aspect_ratio: 1.5, align_self: :end, align_content: :between, gap_x: 5, gap_y: 6,
      reverse: true, wrap: :reverse, overflow_x: :hidden, overflow_y: :visible, scrollbar_width: 9, visible: false
    }
    assert_equal options, GPUI.style(**options).pixels
  end

  # allium:GPUI/FlexibleSpacing
  def test_percentages_and_auto
    style = GPUI.style(margin_left: :auto, margin: "2.5%", left: "50%", top: -4, padding: "10%", padding_x: "1%")
    assert_equal({ margin_left: :auto, margin: "2.5%", left: "50%", top: -4, padding: "10%", padding_x: "1%" }, style.pixels)
    [{ padding: :auto }, { padding: "101%" }, { margin: "-5%" }, { left: "wide" }, { padding_left: -1 }].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { GPUI.style(**bad) }
    end
  end

  # allium:GPUI/FontStyle
  # allium:GPUI/TextDecoration
  # allium:GPUI/TruncationSide
  def test_text_options
    style = GPUI.style(weight: :semibold, italic: true, font_features: { liga: false, "ss01" => 2 }, font_fallbacks: ["Noto Sans KR"],
                       text_background: "#102030", decoration: :underline, decoration_color: "#ff0000",
                       decoration_style: :wavy, decoration_width: 2, truncate: :middle)
    wire = style.pixels
    assert_equal [["liga", 0], ["ss01", 2]], wire.fetch(:font_features)
    assert_equal ["Noto Sans KR"], wire.fetch(:font_fallbacks)
    assert_equal [:semibold, true, :middle, :wavy, 2], wire.values_at(:weight, :italic, :truncate, :decoration_style, :decoration_width)
    assert_equal [GPUI.style(color: "#102030").pixels.fetch(:color), GPUI.style(color: "#ff0000").pixels.fetch(:color)],
                 wire.values_at(:text_background, :decoration_color)
    assert_predicate style.font_features, :frozen?
    assert_predicate style.font_fallbacks.first, :frozen?
  end

  # allium:GPUI/PointerShape
  # allium:GPUI/FontStyle
  def test_invalid_values_are_rejected
    [{ cursor: :hand }, { border_style: :dotted }, { border_width_left: 1.5 }, { radius_top_left: -1 }, { position: :fixed },
     { aspect_ratio: 0 }, { aspect_ratio: Float::NAN }, { align_self: :middle }, { align_content: :baseline }, { gap_x: -1 },
     { reverse: 1 }, { wrap: :yes }, { overflow_x: :scroll }, { visible: nil.to_s }, { weight: 700 }, { italic: :yes },
     { font_features: { "toolong" => 1 } }, { font_features: { liga: -1 } }, { font_features: [] }, { font_fallbacks: [""] },
     { font_fallbacks: "Arial" }, { font_fallbacks: ["A"] * 17 }, { text_background: "red" }, { decoration_style: :dotted },
     { decoration_width: 0 }, { truncate: :left }, { scrollbar_width: -1 }, { unknown_option: 1 }].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { GPUI.style(**bad) }
    end
  end

  # allium:GPUI/SideStyle
  def test_merge_keeps_and_overrides_details
    base = GPUI.style(cursor: :arrow, padding_left: 3, font_features: { liga: 0 })
    merged = base.merge(GPUI.style(cursor: :crosshair))
    assert_equal [:crosshair, 3], [merged.cursor, merged.padding_left]
    assert_equal base.font_features, merged.font_features
  end

  # allium:GPUI/FontStyle
  def test_text_and_spans_accept_every_weight
    session = GPUI::Session.new do |ui|
      ui.text("a", weight: :light)
      ui.rich_text { |line| line.span("b", weight: :extra_bold) }
    end
    text, rich = JSON.parse(session.snapshot).fetch("children")
    assert_equal ["light", "extra_bold"], [text.fetch("weight"), rich.fetch("spans").first.fetch("weight")]
    assert_raises(ArgumentError) { GPUI::Session.new { |ui| ui.text("a", weight: :heavy) }.snapshot }
  end
end
