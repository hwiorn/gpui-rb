require "minitest/autorun"
require "gpui"

class SurfaceKeysTest < Minitest::Test
  def test_routing_and_frozen_events
    seen = []
    windows = GPUI::Windows.new
    2.times do |i|
      windows.window do |ui|
        ui.interactive(on_key_down: ->(event) { seen << [i, event] }) { |area| area.text("area") }
      end
    end
    node = JSON.parse(windows.frames.last).fetch("children").first
    windows.open(42, 1)
    session = windows.fetch(42)
    patch = JSON.parse(session.key(node.fetch("id"), "key_down", "right", 15, true))
    assert_equal 1, seen.first.first
    event = seen.first.last
    assert_instance_of GPUI::KeyEvent, event
    assert_equal [:key_down, "right", true, true, true, true, true, nil, false], event.deconstruct
    assert_predicate event, :frozen?
    assert_predicate event.key, :frozen?
    replacement = patch.fetch("patch").first.last
    assert_equal node.fetch("focus_slot"), replacement.fetch("focus_slot")
    refute_equal node.fetch("id"), replacement.fetch("id")
    assert_nil session.key(node.fetch("id"), "key_down", "right")
    assert_nil session.key(replacement.fetch("id"), "key_up", "right")
    assert_equal 1, seen.length
  end

  # allium:GPUI/FocusOwnership
  def test_repeated_binding_uses_distinct_slots_and_releases_absent_owners
    value = GPUI.state(0)
    model = GPUI::TableModel.new(["Item"], count: 2) { |i| [i.to_s] }
    visible = true
    session = GPUI::Session.new do |ui|
      2.times { ui.virtual_table(model, selected: value) } if visible
    end
    slots = -> { JSON.parse(session.snapshot)["children"].map { |child| child.fetch("focus_slot") } }
    initial = slots.call
    assert_equal 2, initial.uniq.size
    assert_equal initial, slots.call
    visible = false
    assert_empty slots.call
    visible = true
    assert_empty initial & slots.call
  end

  def test_invalid_focus_keys_fail_before_append
    model = GPUI::TableModel.new(["Item"], count: 2) { |i| [i.to_s] }
    tree = GPUI.build do |ui|
      assert_raises(TypeError) { ui.interactive(focus_key: [], on_key_down: ->(_) {}) {} }
      assert_raises(TypeError) { ui.slider("N", GPUI.state(0), min: 0, max: 5, focus_key: false, disabled: true) }
      assert_raises(ArgumentError) { ui.virtual_table(model, focus_key: " ") }
    end
    assert_empty tree.children
  end

  def test_validation_and_errors
    assert_raises(TypeError) { GPUI.build { |ui| ui.interactive(on_key_up: false) {} } }
    session = GPUI::Session.new do |ui|
      ui.interactive(on_key_down: ->(_) { raise IOError, "key" }) {}
    end
    session.snapshot
    assert_raises(IOError) { session.key(0, :key_down, "enter") }
  end
end
