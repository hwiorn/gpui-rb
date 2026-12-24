# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeA11yPlatformTest < Minitest::Test
  A = GPUI::Accessibility

  # allium:GPUI/AccessibleControls
  def test_accesskit_tree_after_activation
    original = GPUI.method(:native_run)
    nodes = {}
    GPUI.define_singleton_method(:native_run) do |frames|
      nodes.replace(JSON.parse(test_accessible_tree(frames)).fetch("nodes"))
    end
    GPUI.run do |ui|
      leaf = A.node(:grid_cell, id: "left", label: "Channel", row_index: 1, column_index: 0, selected: false)
      grid = A.node(:grid, label: "Mixer", children: [leaf], row_count: 2, column_count: 1)
      ui.accessible(grid) { |box| box.text("Levels") }
      slider = A.node(:slider, label: "Master", description: "Adjust output", min: 0, max: 10,
                      numeric_value: 4, step: 2, orientation: :horizontal, actions: { increment: -> {} })
      ui.button("Adjust", a11y: slider, tooltip: "Fallback") {}
      ui.button("Muted", disabled: true, a11y: A.switch(false)) {}
      ui.button("About", tooltip: "Open details") {}
    end
    by_label = nodes.values.to_h { |n| [n.dig("aria", "label"), n] }
    grid = by_label.fetch("Mixer")
    assert_equal ["Grid", 2, 1], grid.fetch("aria").values_at("role", "row_count", "column_count")
    cell = grid.fetch("children").map { |key| nodes.fetch(key) }.find { |n| n.dig("aria", "label") == "Channel" }
    assert_equal ["GridCell", 1, 0, false], cell.fetch("aria").values_at("role", "row_index", "column_index", "selected")
    slider = by_label.fetch("Master").fetch("aria")
    assert_equal ["Slider", "Adjust output", "Horizontal", 0, 4, 10, 2],
                 slider.values_at("role", "description", "orientation", "min_numeric_value", "numeric_value",
                                  "max_numeric_value", "numeric_value_step")
    assert_includes slider.fetch("on_action"), "Increment"
    muted = by_label.fetch("Muted").fetch("aria")
    assert_equal ["Switch", "False"], muted.values_at("role", "toggled")
    assert_empty muted.fetch("on_action", [])
    assert_equal "Open details", by_label.fetch("About").dig("aria", "description")
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/AccessibleControls
  def test_action_payload_and_callback_error_at_ruby_boundary
    # TestWindow supports activation but no injection of OS ActionRequests.
    # Exercise the actual callback token and dispatch route, not an OS action.
    original = GPUI.method(:native_run)
    failure = ArgumentError.new("set value failed")
    seen = []
    GPUI.define_singleton_method(:native_run) do |frames|
      native_validate(frames.first)
      dispatch_open(17, 0)
      token = JSON.parse(frames.first).dig("children", 0, "a11y", "actions", "set_value")
      dispatch_accessibility(17, token, "5.25")
    rescue ArgumentError
      raise RuntimeError, "bridge failure"
    end
    caught = assert_raises(ArgumentError) do
      GPUI.run do |ui|
        info = A.node(:slider, actions: { set_value: ->(value) { seen << value; raise failure } })
        ui.button("Volume", a11y: info) {}
      end
    end
    assert_same failure, caught
    assert_equal [5.25], seen
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/AccessibleControls
  def test_invalid_semantics_are_rejected_before_paint
    session = GPUI::Session.new do |ui|
      ui.button("Adjust", a11y: A.node(:slider, min: 0, max: 2, numeric_value: 1)) {}
    end
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    [{role: "generic_container"}, {actions: {fake: 1}}, {step: 0}, {numeric_value: 3},
     {children: [{role: "label"}]}, {children: [{role: "label", id: "a"}, {role: "label", id: "a"}]}].each do |bad|
      mutated = JSON.parse(JSON.generate(frame))
      mutated.dig("children", 0, "a11y").merge!(bad.transform_keys(&:to_s))
      assert_raises(ArgumentError, bad.inspect) { GPUI.send(:native_validate, JSON.generate(mutated)) }
    end
  end
end
