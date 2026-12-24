# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class NativeSessionLifetimeTest < Minitest::Test
  # allium:GPUI/Viewport
  def test_failed_open_releases_the_window_and_retains_the_original_exception
    group = GPUI::Windows.new
    failure = RuntimeError.new("could not bind the next viewport")
    client = nil
    group.window(on_open: -> { client = GPUI.desktop; raise failure }) { |ui| ui.text("Failed") }
    group.window { |ui| ui.text("Ready") }
    group.frames
    group.open(9, 1)
    assert_same failure, assert_raises(RuntimeError) { group.open(7, 0) }
    assert client.closed?, "a failed startup must free its desktop and viewport claims immediately"
    assert_raises(KeyError) { group.fetch(7) }
    assert_includes group.fetch(9).snapshot, "Ready"
    refute group.busy?
  ensure
    group&.shutdown
  end

  # allium:GPUI/Viewport
  def test_duplicate_open_preserves_both_the_live_and_the_pending_window
    group = GPUI::Windows.new
    group.window { |ui| ui.text("First") }
    group.window { |ui| ui.text("Second") }
    group.frames
    group.open(9, 0)
    assert_raises(ArgumentError) { group.open(9, 1) }
    assert_includes group.fetch(9).snapshot, "First"
    group.open(12, 1)
    assert_includes group.fetch(12).snapshot, "Second"
  ensure
    group&.shutdown
  end

  # allium:GPUI/Viewport
  def test_standalone_failed_start_releases_tasks_and_observers
    client = nil
    label = GPUI.state("Ready")
    session = GPUI::Session.new(on_open: -> {
      client = GPUI.desktop
      GPUI.tasks.after(200) { raise "retired task fired" }
      raise "startup failed"
    }) { |ui| ui.text(label.value) }
    session.snapshot
    assert_equal "startup failed", assert_raises(RuntimeError) { session.start }.message
    assert client.closed?
    label.value = "No refresh expected"
    refute session.busy?
    assert_nil session.poll
  ensure
    session&.close
  end
end
