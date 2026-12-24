# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class SystemEventsTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/KeepAwake
  def test_sleep_requests_are_validated_and_queued
    commands = lambda do
      GPUI.desktop.prevent_sleep("Exporting") { |granted| granted }
      GPUI.desktop.prevent_sleep("Quietly")
      GPUI.desktop.allow_sleep
      assert_raises(ArgumentError) { GPUI.desktop.prevent_sleep("") }
      assert_raises(TypeError) { GPUI.desktop.prevent_sleep(nil) }
    end
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    wires = @app.effects.map { |_, json| JSON.parse(json) }
    assert_equal [["prevent_sleep", "Exporting"], ["allow_sleep", nil], ["prevent_sleep", "Quietly"], ["allow_sleep", nil]],
      wires.map { |wire| [wire.fetch("kind"), wire["reason"]] }
  end

  # allium:GPUI/KeepAwake
  # allium:GPUI/SystemStatus
  def test_driver_replies
    seen = []
    ask = lambda do
      GPUI.desktop.prevent_sleep("Exporting") { |granted| seen << granted }
      GPUI.desktop.system_status { |status| seen << status }
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    [nil, "yes"].each { |bad| assert_raises(ArgumentError) { @driver.reply(:prevent_sleep, bad) } }
    @driver.reply(:prevent_sleep, false)
    status = GPUI::SystemStatus.new(power_mode: :low_power, thermal_state: :serious)
    [nil, {power_mode: :low_power}].each { |bad| assert_raises(ArgumentError) { @driver.reply(:system_status, bad) } }
    @driver.reply(:system_status, status)
    assert_equal [false, status], seen
  end

  # allium:GPUI/KeepAwake
  def test_a_replaced_or_released_request_is_not_answered
    ask = lambda do
      GPUI.desktop.prevent_sleep("First") { flunk "replaced" }
      GPUI.desktop.prevent_sleep("Second") { flunk "released" }
      GPUI.desktop.allow_sleep
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    2.times { @driver.reply(:prevent_sleep, true) }
  end

  # allium:GPUI/SystemStatus
  def test_status_values_are_checked
    assert_raises(ArgumentError) { GPUI::SystemStatus.new(power_mode: :turbo, thermal_state: :nominal) }
    assert_raises(ArgumentError) { GPUI::SystemStatus.new(power_mode: :unknown, thermal_state: :hot) }
  end

  # allium:GPUI/SystemEvents
  def test_events_reach_only_windows_that_asked
    seen = []
    @app = GPUI::Windows.new
    @app.window(on_system_event: ->(event) { seen << event }) { |ui| ui.text(seen.join(",")) }
    @app.window { |ui| ui.text("x") }
    assert JSON.parse(@app.frames.first).dig("window", "observe_system")
    refute JSON.parse(@app.frames.last).fetch("window").key?("observe_system")
    @app.open(1, 0)
    @app.open(2, 1)
    assert @app.system_event(1, "sleep")
    assert @app.system_event(1, "wake")
    refute @app.system_event(2, "sleep")
    @app.close(1)
    refute @app.system_event(1, "thermal")
    assert_equal %i[sleep wake], seen
    assert_raises(TypeError) { GPUI::Session.new(on_system_event: true) {} }
  end

  # allium:GPUI/SystemEvents
  def test_driver_event_rebuilds
    last = GPUI.state(:none)
    @driver = GPUI::Testing::Driver.new(on_system_event: ->(event) { last.value = event }) { |ui| ui.text(last.value.to_s) }
    assert @driver.system_event(:thermal).text?("thermal")
    assert_raises(ArgumentError) { @driver.system_event(:power) }
  end
end
