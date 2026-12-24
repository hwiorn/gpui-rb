# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

class NativeAccessibleRequestsTest < Minitest::Test
  A = GPUI::Accessibility

  def test_private_request_adapters_are_not_public_callbacks
    received = []
    node = A.node(:list_box_option, id: "option", requests: { focus: ->(request) { received << request } })
    refute_respond_to node, :requests
    session = GPUI::Session.new { |ui| ui.accessible(node) { |element| element.text("Option") } }
    token = JSON.parse(session.snapshot).dig("children", 0, "a11y", "actions", "focus")
    session.accessibility_action(token, "null")
    assert_equal [:focus, "option"], [received.fetch(0).action, received.fetch(0).target_id]
  ensure
    session&.close
  end

  # allium:GPUI/ScopeAccess
  def test_virtual_focus_and_active_child_do_not_move_keyboard_focus
    seen = []
    item = A.node(:list_box_option, id: "item", requests: { focus: ->(request) { seen << request } })
    group = A.node(:list_box, active_child: "item", children: [item])
    session = GPUI::Session.new { |ui| ui.accessible(group) { |box| box.text("Options") } }
    data = JSON.parse(session.snapshot).dig("children", 0, "a11y")
    assert_equal "item", data["active_child"]
    token = data.dig("children", 0, "actions", "focus")
    session.accessibility_action(token, "null")
    request = seen.fetch(0)
    assert_instance_of A::Request, request
    assert_equal [:focus, "item", :none, nil], [request.action, request.target_id, request.kind, request.data]
  end

  # allium:GPUI/ScopeAccess
  def test_selection_request_is_immutable_and_disabled_handlers_are_removed
    seen = []
    handler = ->(r) { seen << r }
    session = GPUI::Session.new do |ui|
      info = A.node(:document, id: "doc", disabled: !seen.empty?, requests: { set_text_selection: handler })
      ui.accessible(info) { |block| block.text("Text") }
    end
    token = JSON.parse(session.snapshot).dig("children", 0, "a11y", "actions", "set_text_selection")
    session.accessibility_action(token, '[[123,4],[456,7]]')
    request = seen.first
    assert_equal :set_text_selection, request.kind
    assert_equal [[123, 4], [456, 7]], request.data
    assert_raises(FrozenError) { request.data.first.clear }
    assert_nil session.accessibility_action(token, "null")
    assert_equal 1, seen.size
  end

  # allium:GPUI/ScopeAccess
  def test_native_tag_preserves_text_distinct_from_scroll_unit
    seen = []
    session = GPUI::Session.new do |ui|
      info = A.node(:document, requests: { scroll_down: ->(request) { seen << request } })
      ui.accessible(info) { |box| box.text("Text") }
    end
    token = JSON.parse(session.snapshot).dig("children", 0, "a11y", "actions", "scroll_down")
    session.accessibility_action(token, '{"kind":"value","data":"page"}')
    assert_equal :value, seen.first.kind
    assert_equal "page", seen.first.data
  end

  # allium:GPUI/ScopeAccess
  def test_invalid_requests_and_ambiguous_targets
    assert_raises(ArgumentError) { A.node(:list, active_child: "missing") }
    assert_raises(ArgumentError) { A.node(:list, active_child: "x", children: [A.node(:button, id: "x", disabled: true)]) }
    assert_raises(ArgumentError) { A.node(:button, requests: { click: ->(_) {} }, actions: { click: -> {} }) }
    assert_raises(ArgumentError) { A.node(:button, requests: { fake: ->(_) {} }) }
    assert_raises(TypeError) { A.node(:button, requests: { click: 1 }) }
  end

  # allium:GPUI/ScopeAccess
  def test_keyed_wrappers_keep_identity_after_reorder
    order = %w[first second]
    session = GPUI::Session.new do |ui|
      order.each { |id| ui.accessible(A.node(:group, id: id)) { |box| box.text(id) } }
    end
    before = JSON.parse(session.snapshot).fetch("children")
    order.reverse!
    assert_equal before.reverse, JSON.parse(session.snapshot).fetch("children")
  end

  # allium:GPUI/ScopeAccess
  def test_deep_nodes_use_bounded_flat_wire_and_expire_after_removal
    seen = []
    leaf = A.node(:button, id: "change", requests: { click: ->(request) { seen << request.target_id } })
    root = 4096.times.reduce(leaf) { |child, i| A.node(:group, id: "g#{i}", children: [child]) }
    session = GPUI::Session.new do |ui|
      ui.accessible(root) { |box| box.text("Tree") } if seen.empty?
    end
    rows = JSON.parse(session.snapshot).dig("children", 0, "a11y", "children")
    assert_equal 4096, rows.size
    assert_equal (0...4096).to_a, rows.map { |row| row.fetch("parent") }
    assert rows.none? { |row| row.key?("children") }
    token = rows.last.dig("actions", "click")
    session.accessibility_action(token, "null")
    assert_nil session.accessibility_action(token, "null")
    assert_equal ["change"], seen
    muted = GPUI::Session.new { |ui| ui.button("Tree", disabled: true, a11y: root) { flunk } }
    refute JSON.parse(muted.snapshot).dig("children", 0, "a11y", "children").last.key?("actions")
  end

  # allium:GPUI/ScopeAccess
  def test_shared_subtree_expansion_is_bounded
    tree = A.node(:group, id: "root")
    assert_raises(ArgumentError) do
      20.times do
        pair = %w[left right].map { |key| A.node(:group, id: key, children: [tree]) }
        tree = A.node(:group, id: "root", children: pair)
      end
    end
  end

  # allium:GPUI/ScopeAccess
  def test_reject_invalid_tagged_request_ranges
    session = GPUI::Session.new do |ui|
      ui.button("Action", a11y: A.node(:button, requests: { custom_action: ->(_) { flunk } })) {}
    end
    token = JSON.parse(session.snapshot).dig("children", 0, "a11y", "actions", "custom_action")
    [{ kind: "custom_action", data: 2**31 }, { kind: "custom_action", data: -(2**31)-1 },
     { kind: "set_text_selection", data: [[2**64, 0], [0, 4]] }, { kind: false, data: nil },
     { kind: "none" }, { kind: "scroll_hint", data: "bogus" }].each do |invalid|
      assert_raises(ArgumentError) { session.accessibility_action(token, JSON.generate(invalid)) }
    end
  end
end
