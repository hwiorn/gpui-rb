# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

class NativeSemanticsTest < Minitest::Test
  A = GPUI::Accessibility

  # allium:GPUI/AccessibleControls
  def test_stable_wrapper_identity
    info = A.node(:group, id: "meters")
    session = GPUI::Session.new { |ui| ui.accessible(info) { |box| box.text("Output") } }
    assert_equal session.snapshot, session.snapshot
  end

  # allium:GPUI/AccessibleControls
  def test_disabled_node_suppresses_callbacks_and_button_click
    disabled = A.node(:button, disabled: true, actions: { click: -> { flunk } })
    session = GPUI::Session.new do |ui|
      ui.button("Unavailable", a11y: disabled) { flunk }
      ui.accessible(disabled) { |box| box.text("Unavailable") }
    end
    button, wrapper = JSON.parse(session.snapshot).fetch("children")
    assert_equal true, button.fetch("disabled")
    [button, wrapper].each do |node|
      assert_equal true, node.dig("a11y", "disabled")
      refute node.fetch("a11y").key?("actions")
    end
    session.snapshot(button.fetch("id"))
    assert_raises(TypeError) { A.node(:group, disabled: 1) }
  end

  # allium:GPUI/AccessibleControls
  def test_scoped_virtual_actions_expire_and_respect_disabled_ancestors
    calls = []
    leaf = A.node(:slider, id: "level", actions: { set_value: ->(value) { calls << value } })
    groups = %w[left right].map do |id|
      A.node(:group, id:, disabled: id == "right", children: [leaf])
    end
    info = A.node(:group, children: groups)
    session = GPUI::Session.new do |ui|
      ui.accessible(info) { |box| box.text("Output") } if calls.empty?
    end
    left, right = JSON.parse(session.snapshot).dig("children", 0, "a11y", "children")
    token = left.dig("children", 0, "actions", "set_value")
    assert_kind_of Integer, token
    refute right.dig("children", 0).key?("actions")
    session.accessibility_action(token, "2.5")
    assert_nil session.accessibility_action(token, "3.5")
    assert_equal [2.5], calls
    assert_raises(ArgumentError) { A.node(:group, children: [leaf, leaf]) }
    assert_raises(ArgumentError) { A.node(:group, children: [A.node(:button, id: "x", actions: { focus: -> {} })]) }
  end
end
