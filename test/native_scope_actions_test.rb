# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

# allium:GPUI/ScopeActions
class NativeScopeActionsTest < Minitest::Test
  def test_keyboard_and_programmatic_action_snapshot
    source = {"document" => ["🔎", 24, true]}
    action = GPUI::ScopeAction.new(:open, payload: source)
    source["document"].clear
    assert_equal ["🔎", 24, true], action.payload["document"]
    assert_predicate action.payload["document"], :frozen?
    app = GPUI::Session.new do |ui|
      ui.event_scope(key: :list, bubble: [:action], on_event: ->(_) {},
                     bindings: {"enter" => action, "escape" => "cancel"}) do |pad|
        pad.button("Open") { GPUI.desktop.dispatch_action(action) }
      end
    end
    root = JSON.parse(app.snapshot)["children"].first
    assert_equal "cancel", root.dig("bindings", "escape")
    assert_equal({"name" => "open", "payload" => action.payload}, root.dig("bindings", "enter"))
    app.snapshot(root.dig("child", "children", 0, "id"))
    command = JSON.parse(app.drain_effects.fetch(0))
    assert_equal "dispatch_action", command["kind"]
    assert_equal root.dig("bindings", "enter"), command["action"]
    assert_raises(RuntimeError) { GPUI.desktop.dispatch_action(action) }
  end

  def test_exact_matches_filter_phase_data_and_retire_on_unmount
    loaded, log = true, []
    action = GPUI::ScopeAction.new(:open, payload: {"id" => 7})
    app = GPUI::Session.new do |ui|
      if loaded
        ui.event_scope(key: :outer, actions: [:open], capture: [:action], on_event: ->(e) { log << e }) do |outer|
          outer.event_scope(key: :inner, actions: [action], bubble: [:action], on_event: ->(e) {
            log << e
            e.stop_propagation
          }) { |inner| inner.text("Open") }
        end
      end
    end
    root = JSON.parse(app.snapshot)["children"].first
    parent = root.fetch("id")
    child = root.dig("child", "children", 0, "id")
    exact = JSON.generate(action: :open, payload: action.payload)
    assert_equal 0, app.route_event(parent, "capture", "action", exact)
    app.route_event(parent, "capture", "action", '{"action":"opened"}')
    app.route_event(child, "capture", "action", exact)
    app.route_event(child, "bubble", "action", '{"action":"open","payload":{"id":8}}')
    app.route_event(child, "bubble", "action", '{"action":"open","payload":{"id":7.0}}')
    app.route_event(child, "bubble", "action", '{"action":"previous_control"}')
    assert_equal 1, app.route_event(child, "bubble", "action", exact)
    assert_equal [:capture, :bubble], log.map(&:phase)
    assert_equal action.payload, log.last.payload
    assert_predicate log.last.payload, :frozen?
    loaded = false
    app.snapshot
    loaded = true
    app.snapshot
    assert_equal 0, app.route_event(child, "bubble", "action", exact)
    app.close
    assert_equal 0, app.route_event(parent, "capture", "action", exact)
    assert_equal 2, log.length
  end

  def test_payload_validation_and_callback_failures
    assert_raises(TypeError) { GPUI::ScopeAction.new(:open, payload: {"ref" => Object.new}) }
    assert_raises(TypeError) { GPUI::ScopeAction.new(:open, payload: {id: 1}) }
    assert_raises(ArgumentError) { GPUI::ScopeAction.new(:open, payload: {"n" => Float::INFINITY}) }
    assert_raises(ArgumentError) { GPUI::ScopeAction.new(:next_control) }
    app = GPUI::Session.new do |ui|
      ui.event_scope(key: :pad, bubble: [:action], actions: [:open],
                     on_event: ->(_) { raise IOError, "failed" }) { |area| area.text("Pad") }
    end
    id = JSON.parse(app.snapshot)["children"].first.fetch("id")
    assert_raises(IOError) { app.route_event(id, "bubble", "action", '{"action":"open"}') }
  end

  def test_selector_has_actual_native_capability_and_accepts_paths
    refute GPUI::EventScope.debug_selectors? unless GPUI.respond_to?(:native_debug_selectors)
    app = GPUI::Session.new do |ui|
      ui.event_scope(key: :pad, bubble: [:press], debug_selector: "pad/items[0].🔎",
                     on_event: ->(_) {}) { |area| area.text("Item") }
    end
    assert_equal "pad/items[0].🔎", JSON.parse(app.snapshot)["children"].first.fetch("debug_selector")
  end
end
