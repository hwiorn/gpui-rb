# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeTipsPlatformTest < Minitest::Test
  def tip(hoverable)
    GPUI.tooltip(description: "Output meter", delay_ms: 200, hoverable: hoverable) do |box|
      box.text("Output meter")
      box.text("Adjust using the slider")
    end
  end

  # allium:GPUI/AccessibleControls
  def test_hover_delay_and_dismiss_in_memory
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) { |frames| scenes.replace(JSON.parse(test_tip_frames(frames))) }
    [false, true].each do |hoverable|
      hint = tip(hoverable)
      GPUI.run { |ui| ui.button("Mixer", tooltip: hint, style: GPUI.style(width: 180, height: 60)) {} }
      initial, before, visible, dismissed = scenes
      assert_equal initial, before
      assert_operator visible, :>, before
      assert_equal initial, dismissed
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/AccessibleControls
  def test_malformed_tooltip_never_reaches_delayed_renderer
    frame = JSON.parse(GPUI::Session.new { |ui| ui.button("Mixer", tooltip: tip(true)) {} }.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    [{delay_ms: 60_001}, {description: "   "}, {child: {kind: "button"}}, {child: {kind: "row", style: {}, gap: 0, children: []}}].each do |bad|
      mutated = JSON.parse(JSON.generate(frame))
      mutated.dig("children", 0, "tooltip").merge!(bad.transform_keys(&:to_s))
      assert_raises(ArgumentError, bad.inspect) { GPUI.send(:native_validate, JSON.generate(mutated)) }
    end
  end
end
