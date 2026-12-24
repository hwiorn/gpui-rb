require "minitest/autorun"
require "gpui"

class StyleTest < Minitest::Test
  def test_theme_priority_and_click
    clicked = 0
    theme = GPUI::Theme.new(background: "#000000", color: "#ffffff", button: GPUI.style(radius: 0))
    session = GPUI::Session.new(theme: theme, density: :compact) do |ui|
      ui.button("ok", style: GPUI.style(color: "#123456")) { clicked += 1 }
    end
    root = JSON.parse(session.snapshot)
    assert_equal 0, root.dig("style", "background")
    button = root.fetch("children").first
    assert_equal 3, button.dig("style", "padding")
    assert_equal 0, button.dig("style", "radius")
    assert_equal 0x123456, button.dig("style", "color")
    session.snapshot(button.fetch("id"))
    assert_equal 1, clicked
  end

  def test_rejects_invalid_style
    assert_raises(ArgumentError) { GPUI.style(color: "broken") }
    assert_raises(ArgumentError) { GPUI.style(width: -1) }
    assert_raises(ArgumentError) { GPUI.build(density: :huge) {} }
    assert_raises(TypeError) { GPUI.build { |ui| ui.text("x", style: "bad") } }
  end

  def test_style_flows_to_nested_elements
    root = GPUI.build(theme: :dark, density: :comfortable) do |ui|
      ui.row(style: GPUI.style(width: 100)) { |r| r.button("x") {} }
    end
    row = root.children.first
    assert_equal 100, row.style.width
    assert_equal 12, row.children.first.style.padding
    assert_predicate row.style, :frozen?
  end
end
