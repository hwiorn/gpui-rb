# frozen_string_literal: true
# allium:GPUI/NativeBrush

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class SurfaceBrushPlatformTest < Minitest::Test
  def test_gradient_background_pattern_and_transparent_color_draw_real_primitives
    plain = draw { |ui| ui.div(style: GPUI.style(width: 50, height: 24)) {} }
    translucent = draw { |ui| ui.div(style: GPUI.style(width: 50, height: 24, background: "#00000000")) {} }
    assert_equal plain.fetch("quads"), translucent.fetch("quads")
    scene = draw do |ui|
      ui.div(style: GPUI.style(width: 64, height: 32, background: { from: "#11223380", to: "#ffffff" },
                               shadow: [GPUI.shadow(blur: 8, spread: 3), GPUI.shadow(blur: 2, inset: true)])) {}
      ui.div(style: GPUI.style(width: 64, height: 32, background: GPUI.pattern(color: "#000000cc"))) {}
      ui.div(style: GPUI.style(width: 64, height: 32, background: "#00000080")) {}
    end
    assert_equal 3, scene.fetch("quads") - plain.fetch("quads")
    assert_equal 2, scene.fetch("shadows") - plain.fetch("shadows")
  end

  def test_hover_style_adds_a_gradient_only_while_pointer_is_inside
    look = { background: GPUI.gradient(from: "#265fa8", to: "#10203080"), radius: 6 }
    assert_hover_quads(look) do |ui, looks|
      ui.div(style: GPUI.style(left: 20, top: 12, width: 120, height: 60, **looks)) {}
    end
  end

  def test_hover_style_on_a_plain_layout
    assert_hover_quads({ background: GPUI.checkerboard(color: "#11223388", size: 4) }) do |ui, looks|
      ui.column(style: GPUI.style(left: 20, top: 12, width: 120, height: 60, **looks)) {}
    end
  end

  def test_group_hover_style_activates_a_sibling_region_not_under_the_pointer
    assert_hover_quads({ background: "#12345680" }) do |ui, looks|
      ui.div(group: "card", style: GPUI.style(left: 20, top: 12, width: 200, height: 60)) do |card|
        group_hover = "card" if looks.key?(:hover)
        card.div(group_hover:, style: GPUI.style(left: 120, top: 0, width: 60, height: 60, **looks)) {}
      end
    end
  end

  def test_invalid_alpha_and_native_brush_schema_are_rejected
    gradient = GPUI.gradient(from: "#123456", to: "#ffffff")
    session = GPUI::Session.new do |ui|
      ui.div(style: GPUI.style(background: gradient, shadow: { blur: 6 }, hover: GPUI.style(radius: 4))) {}
    end
    root = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(root))
    style = root.dig("children", 0, "style")
    ramp = style.fetch("background")
    shade = style.fetch("shadow").first
    [{ "background" => -1 }, { "background" => 0x1000000 }, { "color" => { "rgba" => 1 << 32 } },
     { "border" => { "rgba" => 2, "pointer" => 1 } }, { "background" => ramp.merge("angle" => -1) },
     { "background" => ramp.merge("start" => 0.9, "stop" => 0.5) },
     { "background" => { "kind" => "pattern", "color" => 0, "stripe" => 0, "gap" => 2 } },
     { "shadow" => [shade.merge("blur" => -1)] }, { "shadow" => [shade] * 17 },
     { "hover" => { "style" => { "hover" => 0 } } }].each do |invalid|
      root.fetch("children").first["style"] = style.merge(invalid)
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(root)) }
    end
  end

  private

  # GPUI splits one rounded box into several quads, so the expected count comes
  # from the same box painted with the look permanently instead of on hover.
  def assert_hover_quads(look)
    plain = hover_samples { |ui| yield ui, {} }
    painted = hover_samples { |ui| yield ui, look }
    hovered = hover_samples { |ui| yield ui, { hover: GPUI.style(**look) } }
    assert_equal 1, plain.uniq.size
    assert_equal 1, painted.uniq.size
    assert_operator painted.first, :>, plain.first
    assert_equal [plain.first, painted.first, painted.first, plain.first], hovered
  end

  def hover_samples(&block)
    original = GPUI.method(:native_run)
    samples = []
    GPUI.define_singleton_method(:native_run) { |frames| samples.replace(JSON.parse(test_tip_frames(frames))) }
    GPUI.run(&block)
    samples
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def draw(&block)
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) { |frames| scenes.concat(JSON.parse(test_draw_windows(frames, false))) }
    GPUI.run(&block)
    scenes.fetch(0)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
