# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class WindowInfoTest < Minitest::Test
  INFO = GPUI::WindowInfo.new(x: -5, y: 10, width: 800, height: 600, scale_factor: 2.0, display: 1,
                              active: true, fullscreen: false, maximized: false, appearance: :dark)
  DISPLAY = GPUI::DisplayInfo.new(index: 0, primary: true, x: 0, y: 0, width: 1920, height: 1080, visible: [0, 25, 1920, 1055])

  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/Appearance
  def test_appearance_is_routed_and_deduplicated
    seen = []
    @app = GPUI::Windows.new
    @app.window(on_appearance: ->(mode) { seen << mode }) { |ui| ui.text("x") }
    @app.window { |ui| ui.text("x") }
    assert JSON.parse(@app.frames.first).dig("window", "observe_appearance")
    refute JSON.parse(@app.frames.last).fetch("window").key?("observe_appearance")
    @app.open(1, 0)
    @app.open(2, 1)
    assert @app.appearance(1, "light")
    refute @app.appearance(1, "light")
    assert @app.appearance(1, "dark")
    refute @app.appearance(2, "dark")
    assert_equal %i[light dark], seen
    assert_raises(TypeError) { GPUI::Session.new(on_appearance: :dark) {} }
  end

  # allium:GPUI/Appearance
  def test_driver_appearance_rebuilds
    mode = GPUI.state(:none)
    @driver = GPUI::Testing::Driver.new(on_appearance: ->(value) { mode.value = value }) { |ui| ui.text(mode.value.to_s) }
    assert @driver.appearance(:dark).text?("dark")
    assert_raises(ArgumentError) { @driver.appearance(:blue) }
  end

  # allium:GPUI/WindowInfo
  def test_window_info_replies
    seen = []
    ask = lambda do
      GPUI.desktop.window_info { |info| seen << info }
      GPUI.desktop.displays { |list| seen << list }
      assert_raises(ArgumentError) { GPUI.desktop.window_info }
      assert_raises(ArgumentError) { GPUI.desktop.displays }
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    [nil, {}].each { |bad| assert_raises(ArgumentError) { @driver.reply(:window_info, bad) } }
    @driver.reply(:window_info, INFO)
    [nil, INFO, [INFO]].each { |bad| assert_raises(ArgumentError) { @driver.reply(:displays, bad) } }
    @driver.reply(:displays, [DISPLAY])
    assert_equal [INFO, [DISPLAY]], seen
    assert_predicate seen.last, :frozen?
  end

  # allium:GPUI/FilePreview
  # allium:GPUI/WindowTabs
  def test_commands_are_queued
    commands = lambda do
      GPUI.desktop.preview_file("notes.txt")
      GPUI.desktop.show_character_palette
      GPUI.desktop.merge_windows
      GPUI.desktop.move_tab_to_new_window
      GPUI.desktop.toggle_tab_overview
      assert_raises(ArgumentError) { GPUI.desktop.preview_file("") }
    end
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    wires = @app.effects.map { |_, json| JSON.parse(json) }
    assert_equal %w[preview_file show_character_palette merge_windows move_tab_to_new_window toggle_tab_overview],
      wires.map { |wire| wire.fetch("kind") }
    assert_equal File.expand_path("notes.txt"), wires.first.fetch("path")
  end

  # allium:GPUI/WindowTabs
  def test_tab_group_is_validated
    assert_equal "notes", GPUI::WindowFeatures.new(tab_group: "notes").to_h.fetch(:tab_group)
    refute GPUI::WindowFeatures.new.to_h.key?(:tab_group)
    assert_raises(TypeError) { GPUI::WindowFeatures.new(tab_group: :notes) }
    ["", "a\0b"].each { |bad| assert_raises(ArgumentError) { GPUI::WindowFeatures.new(tab_group: bad) } }
  end
end
