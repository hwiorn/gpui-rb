# frozen_string_literal: true
# allium:GPUI/NativeDimensions

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class SurfaceGeometryPlatformTest < Minitest::Test
  def test_relative_size_end_edges_and_margin_precedence
    bounds = measure(width: 240, height: 120, align: :start) do |box|
      box.div(style: GPUI.style(width: "37.5%", height: "50%", margin: 2, margin_x: 8, margin_left: 6))
      box.div(style: GPUI.style(width: 30, height: 20, right: 10, bottom: 4))
    end
    flow, corner = bounds
    assert_in_delta 90, flow.width, 0.51
    assert_in_delta 60, flow.height, 0.51
    assert_in_delta 194, corner.x - flow.x, 0.51
    assert_in_delta 94, corner.y - flow.y, 0.51
  end

  def test_flex_shrink_preserves_fixed_sibling
    fixed, flexible = measure(width: 200, height: 48) do |box|
      box.div(style: GPUI.style(width: :auto, flex_basis: 120, flex_shrink: 0))
      box.div(style: GPUI.style(flex_basis: "75%", flex_shrink: 1))
    end
    assert_in_delta 120, fixed.width, 0.51
    assert_in_delta 80, flexible.width, 0.51
  end

  def test_inherited_typography_is_visible_in_actual_text_bounds
    big, small, wrapped = measure(width: 480, height: 180, align: :start, font_size: 28,
                                  line_height: 36, white_space: :nowrap) do |box|
      box.text("Measure")
      box.text("Measure", size: 14)
      box.text("One two three", style: GPUI.style(width: 64, white_space: :normal))
    end
    assert_operator big.width, :>, small.width * 1.5
    assert_in_delta 36, big.height, 0.51
    assert_operator wrapped.height, :>, big.height
  end

  def test_invalid_lengths_fail_native_decode_even_for_handwritten_nodes
    session = GPUI::Session.new { |ui| ui.div(style: GPUI.style(width: "50%", flex_basis: :auto)) }
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    [{ width: "50% " }, { height: "-5%" }, { width: 65_536 }, { right: -65_536 },
     { flex_basis: "full" }, { flex_shrink: -1 }, { font_size: 0 }, { white_space: "invalid" },
     { line_height: 0 }, { margin_x: 1.25 }, { min_width: "50%", max_width: "40%" }].each do |invalid|
      frame.fetch("children").first["style"] = invalid
      assert_raises(ArgumentError, invalid.inspect) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  ensure
    session&.close
  end

  private

  def measure(**style, &content)
    original = GPUI.method(:native_run)
    samples = []
    GPUI.define_singleton_method(:native_run) { |frames| test_draw_windows(frames, false) }
    GPUI.run(size: [600, 360]) do |ui|
      ui.div(display: :row, style: GPUI.style(**style),
             on_children_prepainted: ->(bounds) { samples << bounds }, &content)
    end
    refute_empty samples
    samples.last
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
