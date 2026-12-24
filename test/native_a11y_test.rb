# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class NativeA11yTest < Minitest::Test
  A = GPUI::Accessibility

  # allium:GPUI/AccessibleControls
  def test_real_and_synthetic_node_descriptions
    title = +"Current level"
    leaf = A.node(:grid_cell, id: "level", label: title, selected: false, row_index: 0, column_index: 1,
                  value: "Low", level: 1, size_of_set: 3, position_in_set: 2, toggled: :mixed)
    title.clear
    group = A.node(:grid, id: "meter", label: "Meter", row_count: 1, column_count: 2, expanded: true,
                   orientation: :horizontal, active_descendant: true, children: [leaf])
    session = GPUI::Session.new { |ui| ui.accessible(group) { |box| box.text("Low") } }
    node = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "accessible", node.fetch("kind")
    info = node.fetch("a11y")
    assert_equal "grid", info.fetch("role")
    assert_equal true, info.fetch("active_descendant")
    assert_equal "Current level", info.dig("children", 0, "label")
    assert_equal false, info.dig("children", 0, "selected")
    assert_equal "mixed", info.dig("children", 0, "toggled")
    assert_predicate group.metadata[:children], :frozen?
    assert_predicate leaf.metadata[:label], :frozen?
  end

  # allium:GPUI/AccessibleControls
  def test_action_callbacks_are_bound_to_the_current_frame
    calls = []
    session = GPUI::Session.new do |ui|
      info = A.node(:slider, label: "Output volume", description: "Speaker level", keyshortcuts: "Ctrl+Up",
                    numeric_value: 4, min: 0, max: 8, step: 2, placeholder: "Set level",
                    actions: { increment: -> { calls << :up }, decrement: -> { calls << :down } })
      ui.button("Volume", a11y: info) { calls << :click }
      ui.button("Muted", disabled: true, a11y: info) { flunk }
    end
    enabled, disabled = JSON.parse(session.snapshot).fetch("children")
    assert_equal 4, enabled.dig("a11y", "numeric_value")
    refute disabled.fetch("a11y").key?("actions")
    id = enabled.dig("a11y", "actions", "increment")
    session.snapshot(id)
    session.snapshot(id)
    assert_equal [:up], calls
  end

  # allium:GPUI/AccessibleControls
  def test_actions_with_native_data_are_scoped_to_current_frame
    received = []
    session = GPUI::Session.new do |ui|
      control = A.node(:slider, actions: { set_value: ->(value) { received << value } })
      ui.accessible(control) { |box| box.text("Master") }
    end
    id = JSON.parse(session.snapshot).dig("children", 0, "a11y", "actions", "set_value")
    session.accessibility_action(id, "3.25")
    assert_nil session.accessibility_action(id, "7.75")
    assert_equal [3.25], received
  end

  # allium:GPUI/AccessibleControls
  def test_invalid_metadata_fails_before_render
    assert_raises(ArgumentError) { A.node(:generic_container) }
    assert_raises(ArgumentError) { A.node(:bogus) }
    assert_raises(ArgumentError) { A.node(:slider, numeric_value: Float::INFINITY) }
    assert_raises(ArgumentError) { A.node(:slider, min: 3, max: 1) }
    assert_raises(ArgumentError) { A.node(:slider, step: 0) }
    assert_raises(ArgumentError) { A.node(:slider, min: 2, numeric_value: 1) }
    assert_raises(ArgumentError) { A.node(:list_item, size_of_set: 2, position_in_set: 3) }
    assert_raises(ArgumentError) { A.node(:heading, level: 0) }
    assert_raises(TypeError) { A.node(:tab, selected: 1) }
    assert_raises(ArgumentError) { A.node(:heading, label: "bad\0name") }
    assert_raises(ArgumentError) { A.node(:list, children: [A.node(:list_item)]) }
    child = A.node(:list_item, id: "child")
    assert_raises(ArgumentError) { A.node(:list, children: [child, child]) }
    assert_raises(ArgumentError) { A.node(:list, children: [A.node(:list_item, id: "a", actions: { focus: -> {} })]) }
    assert_raises(ArgumentError) { A.node(:list, actions: { other: -> {} }) }
    assert_raises(TypeError) { A.node(:list, actions: { expand: false }) }
  end
end
