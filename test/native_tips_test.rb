# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class NativeTipsTest < Minitest::Test
  def test_nested_tooltip_and_listener_styles
    description = +"Jump to next match"
    hint = GPUI.tooltip(description:, hoverable: true, delay_ms: 75, gap: 4) do |tip|
      tip.row(gap: 2) { |row| row.text("Next", weight: :bold); row.text("F3") }
      tip.text("Find another occurrence")
    end
    description.clear
    session = GPUI::Session.new do |ui|
      ui.button("Next", tooltip: hint, group_active: ["search", "#ABCDEF"], in_focus: "#124578",
                hover_mode: :independent, on_hover: ->(_) {}) {}
      ui.button("Last", tooltip: "End") {}
    end
    next_button, last = JSON.parse(session.snapshot).fetch("children")
    assert_equal "End", last["tooltip"]
    assert_equal 0x124578, next_button["in_focus"]
    assert_equal "independent", next_button["hover_mode"]
    assert_equal ["search", 0xabcdef], next_button["group_active"]
    tree = next_button.fetch("tooltip")
    assert_equal ["Jump to next match", 75, true], tree.values_at("description", "delay_ms", "hoverable")
    assert_equal 4, tree.dig("child", "gap")
    assert_equal "F3", tree.dig("child", "children", 0, "children", 1, "content")
  end

  def test_canvas_and_default_timing
    hint = GPUI.tooltip(description: "Color swatch") do |tip|
      tip.canvas(width: 20, height: 12) { |drawing| drawing.rect(0, 0, 20, 12, fill: "#123456") }
    end
    session = GPUI::Session.new do |ui|
      ui.button("Preview", tooltip: hint, hover_mode: :modality, on_hover: ->(_) {}) {}
    end
    button = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "modality", button["hover_mode"]
    assert_equal false, button["tooltip"]["hoverable"]
    assert_nil button["tooltip"]["delay_ms"]
    assert_equal "canvas", button.dig("tooltip", "child", "children", 0, "kind")
  end

  def test_rejects_invalid_content_and_options
    [{ description: " " }, { description: "x\0" }, { delay_ms: -1 }, { delay_ms: 60_001 },
     { delay_ms: 0.5 }, { hoverable: 1 }].each do |options|
      assert_raises(ArgumentError, TypeError) do
        GPUI.tooltip(**{description: "Tip"}.merge(options)) { |tip| tip.text("info") }
      end
    end
    assert_raises(ArgumentError) { GPUI.tooltip(description: "Tip") {} }
    assert_raises(ArgumentError) do
      GPUI.tooltip(description: "Tip") { |tip| tip.row { |row| row.button("Bad") {} } }
    end
    [{ group_active: [] }, { group_active: ["", "#ffffff"] }, { group_active: ["group", "red"] },
     { in_focus: 1 }, { hover_mode: :independent }, { hover_mode: :bad, on_hover: ->(_) {} }].each do |options|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.button("Test", **options) {} } }
    end
  end
end
