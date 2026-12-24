require "minitest/autorun"
require "gpui"

class AdaptiveTest < Minitest::Test
  def test_layout_and_font_survive_serialization
    family = +"한글 글꼴"
    style = GPUI.style(grow: 1.5, align: :center, justify: :between, wrap: true,
                       font: family, color: "#ff0055", min_width: 80, max_height: 200)
    family.clear
    assert_predicate style.font, :frozen?
    assert_equal "한글 글꼴", style.font
    tree = GPUI::Session.new { |ui| ui.row(style: style) { |r| r.text("파일") } }
    assert_equal({ "grow" => 1.5, "align" => "center", "justify" => "between", "wrap" => true,
                   "font" => "한글 글꼴", "color" => 0xff0055, "min_width" => 80, "max_height" => 200 },
                 JSON.parse(tree.snapshot).dig("children", 0, "style"))
  end

  def test_merge_preserves_plain_defaults_and_false
    assert_empty GPUI.style.pixels
    style = GPUI.style(font: "Example", grow: 1, wrap: true)
    assert_equal({ font: "Example", grow: 0, wrap: false }, style.merge(GPUI.style(grow: 0, wrap: false)).pixels)
  end

  def test_invalid_values
    [{ grow: -1 }, { grow: Float::NAN }, { grow: Float::INFINITY }, { grow: "yes" },
     { align: :between }, { justify: :stretch }, { wrap: :yes }, { font: 3 },
     { font: "  " }, { font: "A\0B" }, { font: "\xff".b }, { min_height: -1 },
     { min_width: 50, max_width: 20 }].each do |options|
      assert_raises(ArgumentError, options.inspect) { GPUI.style(**options) }
    end
  end
end
