# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

# allium:GPUI/EventRouting
class NativeEventsTest < Minitest::Test
  def test_nested_handlers_and_cancellation
    calls = []
    state = GPUI.state("idle")
    app = GPUI::Session.new do |ui|
      ui.event_scope(key: :outer, capture: [:press, :pinch], bubble: [:press], on_event: ->(e) {
        calls << e
        state.value = "changed"
      }) do |outer|
        outer.event_scope(key: :inner, button: :right, bubble: [:press, :exit],
                          on_event: ->(e) { calls << e; e.prevent_default; e.stop_propagation }) do |inner|
          inner.text(state.value)
        end
      end
    end
    root = JSON.parse(app.snapshot).fetch("children").first
    a = root.fetch("id")
    b = root.dig("child", "children", 0, "id")
    refute_equal a, b
    assert_equal 0, app.route_event(a, "capture", "press", '{"button":"right","x":12.0,"y":6.5,"flags":3}')
    assert_equal 0, app.route_event(b, "bubble", "press", '{"button":"left"}')
    assert_equal 3, app.route_event(b, "bubble", "press", '{"button":"right"}')
    assert_equal [:capture, :bubble], calls.map(&:phase)
    assert_equal [:press, :right, 12.0, 6.5, true, true], calls.first.then { |e| [e.kind, e.button, e.x, e.y, e.shift, e.alt] }
    assert_includes app.snapshot, "changed"
    assert_equal 0, app.route_event(a, "capture", "pinch", '{"delta":-0.2,"stage":"moved"}')
    assert_equal(-0.2, calls.last.delta)
    assert_equal :moved, calls.last.stage
  end

  def test_focus_gesture_and_actions_are_scoped_to_live_mount
    seen = []
    mounted = true
    app = GPUI::Session.new do |ui|
      if mounted
        ui.event_scope(key: "pad", focusable: true, key_context: "Pad", in_focus: "#265fa8",
                       bindings: {"enter" => "open"}, debug_selector: "pad", window_control_area: :drag,
                       hit_test: :occlude, capture: [:action, :pressure, :key_up],
                       bubble: [:action, :modifiers, :back, :key_down],
                       on_event: ->(event) { seen << event }) { |box| box.text("Pad") }
      end
    end
    root = JSON.parse(app.snapshot).fetch("children").first
    assert_equal "Pad", root.fetch("key_context")
    assert_equal "pad", root.fetch("debug_selector")
    assert_equal "drag", root.fetch("window_control_area")
    assert_equal({"enter" => "open"}, root.fetch("bindings"))
    assert_equal "occlude", root.fetch("hit_test")
    id = root.fetch("id")
    app.route_event(id, "capture", "action", '{"action":"next_control"}')
    app.route_event(id, "bubble", "modifiers", '{"capslock":true,"flags":12}')
    app.route_event(id, "bubble", "back", '{"stage":"committed","progress":1.0}')
    app.route_event(id, "capture", "pressure", '{"pressure":0.8,"stage":"force"}')
    app.route_event(id, "bubble", "key_down", '{"key":"a","repeat":true}')
    assert_equal :next_control, seen[0].action
    assert seen[1].capslock && seen[1].platform && seen[1].control
    assert_equal [:committed, 1.0], [seen[2].stage, seen[2].progress]
    assert_equal [:force, 0.8], [seen[3].stage, seen[3].pressure]
    assert_equal ["a", true], [seen[4].key, seen[4].repeat]
    mounted = false
    app.snapshot
    mounted = true
    refute_equal id, JSON.parse(app.snapshot).fetch("children").first.fetch("id")
    assert_equal 0, app.route_event(id, "capture", "action", '{"action":"next_control"}')
    assert_equal 5, seen.length
  end

  def test_contract_and_errors
    build = ->(**opts) {
      GPUI::Session.new do |ui|
        ui.event_scope(key: :box, bubble: [:press], on_event: ->(_) { raise "failure" }, **opts) { |area| area.text("box") }
      end
    }
    [{capture: [:move]}, {bubble: [:unknown]}, {hit_test: :unknown}, {button: :invalid}, {bindings: {"tab" => "skip"}}, {window_control_area: :unknown},
     {key_context: "not a context!"}, {bubble: []}, {capture: [:press, :press]}].each do |invalid|
      assert_raises(ArgumentError) { build.call(**invalid).snapshot }
    end
    app = build.call
    id = JSON.parse(app.snapshot).fetch("children").first.fetch("id")
    assert_equal 0, app.route_event(id, "capture", "press", "{}")
    assert_equal "failure", assert_raises(RuntimeError) { app.route_event(id, "bubble", "press", "{}") }.message
  end
end
