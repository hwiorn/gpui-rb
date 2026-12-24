# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeHoverContentPlatformTest < Minitest::Test
  # allium:GPUI/ScopeTips
  def test_render_control_subtrees_on_buttons_and_utf8_text_in_memory
    original = GPUI.method(:native_run)
    samples = []
    GPUI.define_singleton_method(:native_run) { |frames| samples.replace(JSON.parse(test_tip_frames(frames))) }
    hint = GPUI.tooltip(description: "Tools", delay_ms: 200, hoverable: true) do |panel|
      panel.button("Save") { flunk "hover must not activate a tooltip control" }
    end
    [:button, :link].each do |kind|
      GPUI.run do |ui|
        if kind == :button
          ui.button("Tools", tooltip: hint, style: GPUI.style(width: 180, height: 60)) { flunk }
        else
          ui.interactive_text(size: 30) do |line|
            line.link("Open details · café", tooltip: hint) { flunk }
          end
        end
      end
      initial, before, visible, dismissed = samples
      assert_equal initial, before, kind.to_s
      assert_operator visible, :>, before, kind.to_s
      assert_equal initial, dismissed, kind.to_s
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/ScopeTips
  def test_native_passive_tooltip_rejects_hidden_image_action
    hint = GPUI.tooltip(description: "Picture", hoverable: true) do |panel|
      status = panel.image_content { |box| box.button("Action") { flunk } }
      panel.image("missing.png", fallback: status)
    end
    data = JSON.parse(GPUI::Session.new { |ui| ui.button("Preview", tooltip: hint) {} }.snapshot)
    GPUI.send(:native_validate, JSON.generate(data))
    data.dig("children", 0, "tooltip")["hoverable"] = false
    assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(data)) }
  end

  # allium:GPUI/ScopeTips
  def test_native_utf8_and_timing_validation
    hint = GPUI.tooltip(description: "Help", delay_ms: 200) { |panel| panel.text("Accent") }
    frame = GPUI::Session.new do |ui|
      ui.interactive_text { |line| line.span("e\u0301", tooltip: hint) }
    end.snapshot
    GPUI.send(:native_validate, frame)
    [[:end, 1], [:end, 2], [:delay_ms, 60_001]].each do |key, value|
      data = JSON.parse(frame)
      range = data.dig("children", 0, "links", 0)
      target = key == :delay_ms ? range.fetch("tooltip") : range
      target[key.to_s] = value
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(data)) }
    end
  end
end
