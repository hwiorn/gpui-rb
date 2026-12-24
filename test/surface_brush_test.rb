# frozen_string_literal: true
# allium:GPUI/NativeBrush

require "minitest/autorun"
require "gpui"

class SurfaceBrushTest < Minitest::Test
  def test_gradient_background_preserves_space_alpha_and_hard_stops
    from = +"#12345680"
    gradient = GPUI.gradient(from:, to: "#abcdef", angle: 135, start: 0.4, stop: 0.4, space: :oklab)
    from.clear
    assert_instance_of GPUI::Gradient, gradient
    assert_predicate gradient, :frozen?
    assert_equal "#12345680", gradient.from
    assert_predicate gradient.from, :frozen?
    wire = GPUI.style(background: gradient).pixels.fetch(:background)
    assert_equal({ kind: :gradient, from: { rgba: 0x12345680 }, to: 0xabcdef, angle: 135,
                   start: 0.4, stop: 0.4, space: :oklab }, wire)
    short = GPUI.style(background: { from: "#123456", to: "#ffffff" })
    assert_equal GPUI.gradient(from: "#123456", to: "#ffffff"), short.background
    assert_equal :srgb, short.pixels.dig(:background, :space)
    assert_equal({ color: 0x123456, background: 0xffffff }, GPUI.style(color: "#123456", background: "#FFFFFF").pixels)
  end

  def test_hover_style_preserves_theme_and_merges_a_single_native_refinement
    hover = GPUI.style(background: GPUI.pattern(color: "#00000080", stripe: 1.5, gap: 2),
                       color: "#11223344", border: "#00000000", radius: 6, shadow: { blur: 4, spread: -1 })
    style = GPUI.style(hover:)
    session = GPUI::Session.new do |ui|
      ui.button("Open", style:) {}
      ui.div(style:, group_hover: "root") { |box| box.text("Label") }
    end
    first, second = JSON.parse(session.snapshot).fetch("children")
    refute_nil first.dig("style", "background")
    assert_equal first.dig("style", "hover"), second.dig("style", "hover")
    nested = second.dig("style", "hover", "style")
    assert_equal ["pattern", 1.5, 2], nested.fetch("background").values_at("kind", "stripe", "gap")
    assert_equal 0x80, nested.dig("background", "color", "rgba")
    assert_equal 0x11223344, nested.dig("color", "rgba")
    assert_equal 0, nested.dig("border", "rgba")
    assert_equal(-1, nested.dig("shadow", 0, "spread"))
    assert_equal 0x123456, GPUI.style(hover: "#123456").pixels.fetch(:hover)
    assert_equal({ rgba: 255 }, GPUI.style(hover: "#000000ff").pixels.fetch(:hover))
  end

  def test_checkerboard_background_is_an_independent_native_pattern
    brush = GPUI.checkerboard(color: "#265fa880", size: 14.5)
    assert_equal({ kind: :checkerboard, color: { rgba: 0x265fa880 }, size: 14.5 },
                 GPUI.style(background: brush).pixels.fetch(:background))
    [0, -1, Float::NAN, 65_536].each do |size|
      assert_raises(ArgumentError) { GPUI.checkerboard(color: "#ffffff", size:) }
    end
  end

  def test_multiple_shadows_and_negative_spread_have_immutable_defaults
    values = [GPUI.shadow(color: "#ff000080", blur: 8.5, spread: -2, dx: -6, dy: 3),
              GPUI.shadow(color: "#00000066", inset: true, spread: 3)]
    style = GPUI.style(shadow: values)
    values.clear
    assert_predicate style.shadow, :frozen?
    assert_predicate style.shadow.first, :frozen?
    assert_equal 2, style.shadow.length
    outer, inner = style.pixels.fetch(:shadow)
    assert_equal [:shadow, { rgba: 0xff000080 }, 8.5, -2, -6, 3, false],
                 outer.values_at(:kind, :color, :blur, :spread, :dx, :dy, :inset)
    assert inner.fetch(:inset)
    assert_equal GPUI.shadow(blur: 3, spread: 1), GPUI.style(shadow: { blur: 3, spread: 1 }).shadow.first
    assert_equal [], style.merge(GPUI.style(shadow: [])).pixels.fetch(:shadow)
  end

  def test_invalid_alpha_and_malformed_brush_values_are_rejected_before_encoding
    ["#12345", "#1234567", "#123456gg", "#123456789", "ff123456", 0xabcdef, false].each do |bad|
      assert_raises(ArgumentError) { GPUI.style(color: bad) }
      assert_raises(ArgumentError) { GPUI.gradient(from: bad, to: "#ffffff") }
    end
    [{ angle: Float::INFINITY }, { angle: -1 }, { angle: 361 }, { start: 0.7, stop: 0.2 },
     { space: :lab }, { stop: Float::NAN }].each do |options|
      assert_raises(ArgumentError) { GPUI.gradient(from: "#123456", to: "#abcdef", **options) }
    end
    [0, -1, 256, Float::NAN].each { |stripe| assert_raises(ArgumentError) { GPUI.pattern(color: "#123456", stripe:) } }
    [0, -0.01, 256, Float::INFINITY].each { |gap| assert_raises(ArgumentError) { GPUI.pattern(color: "#123456", gap:) } }
    [{ blur: -1 }, { spread: Float::NAN }, { dx: 65_536 }, { inset: 1 }].each do |options|
      assert_raises(ArgumentError) { GPUI.shadow(**options) }
    end
    assert_raises(ArgumentError) { GPUI.style(shadow: [GPUI.shadow] * 17) }
    assert_raises(ArgumentError) { GPUI.style(shadow: { arbitrary: 1 }) }
    assert_raises(ArgumentError) { GPUI.style(background: { from: "#123456" }) }
    assert_raises(ArgumentError) { GPUI.style(hover: GPUI.style(hover: "#123456")) }
  end

  def test_rgb_only_schemas_do_not_drop_alpha_or_reinterpret_gradients
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.rich_text { |line| line.span("No alpha", color: "#11223380") } }
    end
    assert_raises(ArgumentError) do
      GPUI.build do |ui|
        ui.rich_text do |line|
          line.span("ABC")
          line.highlight(0...3, background: "#12345680")
        end
      end
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.interactive_text { |line| line.link("Open", color: "#11223380") {} } }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.text_layout("Hi", id: "label", highlights: [[0, 1, "#11223380"]]) {} }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.event_scope(key: :card, on_event: ->(_) {}, bubble: [:action], in_focus: "#11223380") {} }
    end
    [GPUI.style(background: "#11223380"), GPUI.style(background: GPUI.pattern(color: "#112233"))].each do |style|
      assert_raises(ArgumentError) do
        GPUI.build { |ui| ui.with_spring(key: "unsupported", target: 1, frames: [style, style]) {} }
      end
    end
  end
end
