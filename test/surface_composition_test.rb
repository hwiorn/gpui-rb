# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class SurfaceCompositionTest < Minitest::Test
  # allium:GPUI/NativePath
  # allium:GPUI/NativeCaption
  def test_dashes_and_opacity_compose_on_lines_and_reusable_paths
    draw = GPUI::Drawing.new(180, 120)
    draw.polyline([[0, 1], [10, 1], [10, 12]], color: "#abcdef", dash: [4, 2], opacity: 0.5)
    path = GPUI::Path.new { |p| p.move_to(1, 1); p.line_to(10, 1); p.line_to(10, 12); p.close }
    colors = { from: "#101010", to: "#eeeeee", from_opacity: 0.25, to_opacity: 0.75 }
    draw.gradient_path(path, **colors, opacity: 0.5)
    assert_raises(ArgumentError) { draw.gradient_path(path, **colors, opacity: 1.5) }
    line, fill = draw.finish.shapes
    assert_equal [[4, 2], 0.5], line.values_at(:dash, :opacity)
    assert_equal [0.25, 0.75, 0.5], fill.fetch(:gradient).values_at(:from_opacity, :to_opacity, :opacity)
  end

  # allium:GPUI/NativeGrid
  # allium:GPUI/NativeBrush
  # allium:GPUI/NativeCard
  # allium:GPUI/NativeDimensions
  def test_native_grid_supports_clickable_cards_without_losing_dimensions_or_hover
    session = GPUI::Session.new do |ui|
      ui.div(display: :grid, rows: 2, columns: 3) do |grid|
        card = GPUI.style(column_span: 2, width: "100%", margin: 4, font_size: 16,
                          background: GPUI.gradient(from: "#111111", to: "#222222"),
                          hover: GPUI.style(background: "#44556688"))
        grid.div(style: card, active: "#445566", on_click: -> {}) do |body|
          body.text("Account")
          body.button("Open") {}
        end
      end
    end
    grid = JSON.parse(session.snapshot).fetch("children").first
    child = grid.fetch("children").first
    assert_equal [2, 3], grid.values_at("rows", "columns")
    assert_equal [2, "100%", 4, 16], child.fetch("style").values_at("column_span", "width", "margin", "font_size")
    assert_equal 0x44556688, child.dig("style", "hover", "style", "background", "rgba")
    assert_equal true, child.dig("children", 0, "inherit_size")
    assert_equal true, child.dig("children", 1, "card_child")
  ensure
    session&.close
  end
end
