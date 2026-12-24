# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

class SurfaceCardTest < Minitest::Test
  # allium:GPUI/NativeCard
  def test_nested_button_and_input_keep_distinct_actions
    log = []
    text = GPUI.state("")
    session = GPUI::Session.new do |ui|
      ui.div(on_click: -> { log << :parent }) do |card|
        card.column { |body| body.button("Open") { log << :child } }
        card.input(text)
      end
      ui.interactive(on_press: ->(_) { log << :press }) { |area| area.button("Save") { log << :save } }
    end
    parent, area = JSON.parse(session.snapshot).fetch("children")
    assert_equal "input", parent.dig("children", 1, "kind")
    session.snapshot(parent.dig("children", 0, "children", 0, "id"))
    session.snapshot(area.dig("child", "children", 0, "id"))
    assert_equal %i[child save], log
    session.div_click(JSON.parse(session.snapshot).dig("children", 0, "click"))
    assert_equal %i[child save parent], log
  end

  # allium:GPUI/NativeCard
  def test_hover_hint_rich_content_and_active_color
    tip = GPUI.tooltip(description: "Details", hoverable: true, delay_ms: 120) { |box| box.button("More") {} }
    session = GPUI::Session.new { |ui| ui.div(tooltip: tip, active: "#123ABC") { |box| box.text("Card") } }
    card = JSON.parse(session.snapshot).fetch("children").first
    assert_equal 0x123abc, card.fetch("active")
    assert_equal [true, 120], card.fetch("tooltip").values_at("hoverable", "delay_ms")
    assert_equal "button", card.dig("tooltip", "child", "children", 0, "kind")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.div(active: "red") } }
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.button("Face", appearance: ->(face) { face.div(tooltip: tip) }) {} }
    end
  end

  # allium:GPUI/NativeCard
  def test_retired_action_does_not_activate_replacement
    calls = []
    first = true
    session = GPUI::Session.new do |ui|
      ui.div(on_click: first ? -> { calls << :old } : -> { calls << :new }) do |card|
        card.button("Open") { calls << :child } if first
      end
    end
    old = JSON.parse(session.snapshot).fetch("children").first
    first = false
    current = JSON.parse(session.snapshot).fetch("children").first
    assert_nil session.div_click(old.fetch("click"))
    latest = JSON.parse(session.snapshot(old.dig("children", 0, "id")))
    assert_equal current.fetch("kind"), latest.dig("children", 0, "kind")
    session.div_click(latest.dig("children", 0, "click"))
    assert_equal [:new], calls
  end
end
