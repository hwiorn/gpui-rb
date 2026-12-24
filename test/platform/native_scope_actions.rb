# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

# allium:GPUI/ScopeActions
class NativeScopeActionsPlatformTest < Minitest::Test
  def drive(method, *args, &render)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| send(method, frames, *args) }
    GPUI.run(&render)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_debug_selector_visibility
    drive(:test_scope_selector) do |ui|
      ui.event_scope(key: :pad, debug_selector: "pad/items[0].🔎", bubble: [:press], on_event: ->(_) {}) do |pad|
        pad.canvas(width: 140, height: 80) {}
      end
    end
    assert_equal GPUI.native_debug_selectors, GPUI::EventScope.debug_selectors?
  end

  def test_named_payload_filters_and_cancellation
    seen = []
    exact = GPUI::ScopeAction.new(:open, payload: {"id" => 7})
    other = GPUI::ScopeAction.new(:open, payload: {"id" => 8})
    drive(:test_click_keys, 20, 20, %w[enter escape right]) do |ui|
      ui.event_scope(key: :parent, capture: [:action], bubble: [:action], actions: [:open],
                     on_event: ->(e) { seen << [:parent, e.phase, e.payload["id"]] }) do |outer|
        outer.event_scope(key: :child, actions: [exact], capture: [:action], bubble: [:action],
                          focusable: true, bindings: {"enter" => exact, "escape" => other},
                          on_event: ->(e) {
                            seen << [:child, e.phase, e.payload["id"]]
                            e.stop_propagation if e.phase == :bubble
                          }) { |child| child.canvas(width: 140, height: 80) {} }
      end
    end
    assert_equal [[:parent, :capture, 7], [:child, :capture, 7], [:child, :bubble, 7],
                  [:parent, :capture, 8], [:parent, :bubble, 8]], seen
  end

  def test_programmatic_action_uses_focused_path
    seen = []
    invoke = GPUI::ScopeAction.new(:inspect_item, payload: {"id" => 9})
    drive(:test_scope_dispatch) do |ui|
      ui.event_scope(key: :pad, bubble: [:release, :action], focusable: true, on_event: ->(e) {
        GPUI.desktop.dispatch_action(invoke) if e.kind == :release
        seen << [e.action, e.payload] if e.kind == :action
      }) { |child| child.canvas(width: 140, height: 80) {} }
    end
    assert_equal [[:inspect_item, {"id" => 9}]], seen
  end
end
