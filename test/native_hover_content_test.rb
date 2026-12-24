# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

# allium:GPUI/ScopeTips
class NativeHoverContentTest < Minitest::Test
  def test_passive_visual_tooltip_on_button_and_text
    hint = GPUI.tooltip(description: "Preview") do |tip|
      tip.row do |row|
        row.rich_text { |line| line.span("Café", weight: :bold) }
        row.svg_data('<svg width="12" height="12"><rect width="12" height="12"/></svg>')
        row.image("missing.png", fallback: row.image_content { |box| box.text("Unavailable") })
      end
    end
    session = GPUI::Session.new do |ui|
      ui.button("Show", tooltip: hint) {}
      ui.interactive_text { |line| line.link("Help", tooltip: hint) {} }
    end
    button, line = JSON.parse(session.snapshot).fetch("children")
    [button, line.fetch("links").first].each do |host|
      children = host.dig("tooltip", "child", "children", 0, "children")
      assert_equal %w[rich_text svg image], children.map { |node| node["kind"] }
      assert_equal "Unavailable", children.last.dig("fallback", "children", 0, "content")
    end
  end

  def test_passive_hint_rejects_nested_controls_in_image_status
    [:loading, :fallback].each do |key|
      assert_raises(ArgumentError) do
        GPUI.tooltip(description: "Preview") do |tip|
          status = tip.image_content { |box| box.row { |nested| nested.button("Hidden") {} } }
          tip.image("missing.png", **{fallback: "Missing", key => status})
        end
      end
    end
    assert_raises(ArgumentError) do
      GPUI.tooltip(description: "Preview") { |tip| tip.div(on_click: -> {}) { |box| box.text("Hidden") } }
    end
  end

  def test_passive_tooltip_limits_depth_and_total_nodes
    nested = lambda { |tip, n| n.zero? ? tip.text("end") : tip.row { |row| nested.call(row, n - 1) } }
    assert_raises(ArgumentError) { GPUI.tooltip(description: "Depth") { |tip| nested.call(tip, 31) } }
    assert_raises(ArgumentError) { GPUI.tooltip(description: "Count") { |tip| 4096.times { tip.text("X") } } }
  end

  def test_hoverable_tooltip_controls_dispatch_independently_and_retire
    log = []
    visible = true
    session = GPUI::Session.new do |ui|
      if visible
        tip = GPUI.tooltip(description: "Operations", delay_ms: 0, hoverable: true) do |panel|
          panel.button("Archive") { log << :archive; visible = false }
        end
        ui.button("Document", tooltip: tip) { log << :document }
      else
        ui.button("Other") { log << :other }
      end
    end
    host = JSON.parse(session.snapshot).fetch("children").first
    child = host.dig("tooltip", "child", "children", 0)
    assert_equal "button", child["kind"]
    refute_equal host["id"], child.fetch("id")
    session.update(child.fetch("id"))
    session.update(child.fetch("id"))
    assert_equal [:archive], log
  end

  def test_hover_only_ranges_and_link_controls_preserve_utf8_and_events
    events = []
    session = GPUI::Session.new do |ui|
      help = GPUI.tooltip(description: "Details", hoverable: true, delay_ms: 125) do |box|
        box.button("Pin") { events << :pin }
      end
      ui.interactive_text do |line|
        line.span("🙂 ")
        line.span("e\u0301", tooltip: "Accent", on_hover: ->(inside) { events << [:accent, inside] })
        line.link("열기", tooltip: help, on_hover: ->(inside) { events << [:open, inside] }) { events << :open }
      end
    end
    ranges = JSON.parse(session.snapshot).dig("children", 0, "links")
    assert_equal [[5, 8], [8, 14]], ranges.map { |r| r.values_at("start", "end") }
    refute ranges.first.key?("id")
    assert_equal 125, ranges.last.dig("tooltip", "delay_ms")
    stale = ranges.last.fetch("id")
    [[0, "enter"], [0, "enter"], [1, "enter"], [1, "leave"], [1, "id"],
     [1, "tooltip", "child", "children", 0, "id"]].each do |path|
      ranges = JSON.parse(session.snapshot(ranges.dig(*path))).dig("children", 0, "links")
    end
    session.update(stale)
    assert_equal [[:accent, true], [:accent, false], [:open, true], [:open, false], :open, :pin], events
  end

  def test_lazy_tooltip_buttons_belong_to_their_row
    calls = []
    session = GPUI::Session.new do |ui|
      ui.list(count: 10) do |row, index|
        tip = GPUI.tooltip(description: "Preview", hoverable: true) do |panel|
          panel.button("Pin") { calls << index }
        end
        row.button("Preview", tooltip: tip) { flunk }
      end
    end
    generation = JSON.parse(session.snapshot).dig("children", 0, "generation")
    rows = JSON.parse(session.list_items(0, generation, 2, 4))
    id = rows.last.dig("tooltip", "child", "children", 0, "id")
    session.snapshot(id)
    assert_equal [3], calls
  end

  def test_invalid_ranges_and_callback_failures
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.interactive_text { |line| line.span("e", tooltip: "Hint"); line.span("\u0301") } }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.interactive_text { |line| line.link("x", tooltip: "x\0") {} } }
    end
    tip = GPUI.tooltip(description: "Retry", hoverable: true) { |ui| ui.button("Retry") { raise "Retry failed" } }
    session = GPUI::Session.new { |ui| ui.button("Details", tooltip: tip) {} }
    id = JSON.parse(session.snapshot).dig("children", 0, "tooltip", "child", "children", 0, "id")
    assert_equal "Retry failed", assert_raises(RuntimeError) { session.update(id) }.message
  end
end
