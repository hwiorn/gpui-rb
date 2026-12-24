# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeEventsPlatformTest < Minitest::Test
  def drive(stop:, prevent: false)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_click_keys(frames, 20, 20, %w[enter right]) }
    log = []
    GPUI.run do |ui|
      ui.event_scope(key: "frame", capture: [:press, :action], bubble: [:press, :action],
                     on_event: ->(e) { log << [:frame, e.phase, e.action || e.kind] }) do |frame|
        frame.event_scope(key: "pad", focusable: true, bindings: {"enter" => "confirm"},
                          capture: [:press, :action], bubble: [:press, :action], on_event: ->(e) {
                            log << [:pad, e.phase, e.action || e.kind]
                            e.stop_propagation if stop && e.phase == :bubble
                            e.prevent_default if prevent && e.kind == :press && e.phase == :bubble
                          }) do |pad|
          pad.canvas(width: 140, height: 80) {}
        end
      end
    end
    log
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_capture_bubble_and_binding
    path = [[:frame, :capture], [:pad, :capture], [:pad, :bubble], [:frame, :bubble]]
    assert_equal [:press, :confirm].flat_map { |kind| path.map { |step| [*step, kind] } }, drive(stop: false)
  end

  def test_default_focus_can_be_cancelled_independently_of_ancestor_callbacks
    path = [[:frame, :capture], [:pad, :capture], [:pad, :bubble], [:frame, :bubble]]
    assert_equal path.map { |step| [*step, :press] }, drive(stop: false, prevent: true)
    assert_equal path.take(3).map { |step| [*step, :press] }, drive(stop: true, prevent: true)
  end

  def test_stop_propagation_at_child
    path = [[:frame, :capture], [:pad, :capture], [:pad, :bubble]]
    assert_equal [:press, :confirm].flat_map { |kind| path.map { |step| [*step, kind] } }, drive(stop: true)
  end
end
