require "minitest/autorun"
require "gpui"

class StyleDetailTest < Minitest::Test
  def test_unset_and_explicit_overrides
    assert_empty GPUI.style.pixels
    base = GPUI.style(padding: 8, padding_y: 3, text_align: :center, truncate: true)
    style = base.merge(GPUI.style(padding_x: 0, truncate: false))
    assert_equal({padding: 8, padding_x: 0, padding_y: 3, text_align: :center, truncate: false}, style.pixels)
    assert_nil base.padding_x
    assert_equal true, base.truncate
    assert_equal 65_535, GPUI::Style.new(padding_y: 65_535).padding_y
  end

  def test_theme_and_button_appearance
    theme = GPUI::Theme.new(button: GPUI.style(padding_x: 12, text_align: :center, truncate: true))
    clicks = 0
    session = GPUI::Session.new(theme:, density: :compact) do |ui|
      ui.column(style: GPUI.style(text_align: :right)) do |col|
        col.text("거래량", style: GPUI.style(max_width: 40, truncate: true))
        col.button("A long label", style: GPUI.style(padding_y: 0)) { clicks += 1 }
        col.button("Custom", style: GPUI.style(text_align: :left, truncate: false),
                   appearance: ->(face) { face.text("표시") }) {}
      end
    end
    column = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "right", column.dig("style", "text_align")
    text, button, custom = column.fetch("children")
    assert_equal "거래량", text["content"]
    assert_equal true, text.dig("style", "truncate")
    assert_equal [3, 12, 0, "center", true],
                 button["style"].values_at("padding", "padding_x", "padding_y", "text_align", "truncate")
    assert_equal "A long label", button["label"]
    assert_equal ["left", false], custom["style"].values_at("text_align", "truncate")
    assert_equal "표시", custom.dig("appearance", "children", 0, "content")
    session.snapshot(button["id"])
    assert_equal 1, clicks
  end

  def test_invalid_values
    [{padding_x: -1}, {padding_x: 65_536}, {padding_y: 0.1}, {padding_y: "2"},
     {text_align: :start}, {text_align: "right"}, {truncate: 1}, {truncate: :yes}].each do |kwargs|
      assert_raises(ArgumentError) { GPUI.style(**kwargs) }
    end
  end
end
