require "gpui"
require "minitest/autorun"

class OverlayStyleTest < Minitest::Test
  def test_defaults_and_merge
    assert_empty GPUI.style.pixels
    base = GPUI.style(background: "#ffffff", left: -8, top: 12, opacity: 0.4, border_width: 3)
    layer = base.merge(GPUI.style(left: 0, opacity: 0, border_width: 0))
    assert_equal({background: 0xffffff, left: 0, top: 12, opacity: 0, border_width: 0}, layer.pixels)
    assert_equal [-8, 12, 0.4, 3], [base.left, base.top, base.opacity, base.border_width]
    assert_predicate layer, :frozen?
  end

  def test_theme_and_snapshot
    theme = GPUI::Theme.new(button: GPUI.style(border: "#265fa8", border_width: 4))
    session = GPUI::Session.new(theme:) do |ui|
      ui.column(style: GPUI.style(width: 120, height: 70)) do |col|
        col.button("layer", style: GPUI.style(top: -5, opacity: 0.75)) {}
        col.button("normal", style: GPUI.style(border_width: 1)) {}
      end
    end
    nodes = JSON.parse(session.snapshot).dig("children", 0, "children")
    assert_equal [-5, nil, 0.75, 0x265fa8, 4], nodes.first["style"].values_at("top", "left", "opacity", "border", "border_width")
    assert_equal 1, nodes.last.dig("style", "border_width")
    refute nodes.last["style"].key?("opacity")
    assert_equal [], JSON.parse(session.update(nil))["patch"]
  end

  def test_bounds
    assert_equal 1, GPUI.style(left: -65_535, top: 65_535, opacity: 1, border_width: 65_535).opacity
    [{left: -65_536}, {top: 65_536}, {left: 1.5}, {top: "1"}, {opacity: -0.1}, {opacity: 1.1},
     {opacity: Float::NAN}, {opacity: Float::INFINITY}, {opacity: true}, {border_width: 65_536},
     {border_width: 1.5}, {border_width: -1}].each do |options|
      assert_raises(ArgumentError) { GPUI.style(**options) }
    end
  end
end
