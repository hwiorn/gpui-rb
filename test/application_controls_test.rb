# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ApplicationControlsTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  def queued(&commands)
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    @app.effects.map { |_, json| JSON.parse(json).except("ticket") }
  end

  # allium:GPUI/QuitNotice
  # allium:GPUI/EnvironmentEvents
  def test_driver_reports_application_events
    seen = []
    @driver = GPUI::Testing::Driver.new(on_system_event: ->(event) { seen << event }) { |ui| ui.text("x") }
    %i[quit keyboard_layout displays text_scale].each { |event| @driver.system_event(event) }
    assert_equal %i[quit keyboard_layout displays text_scale], seen
  end

  # allium:GPUI/QuitNotice
  def test_every_window_can_save_when_one_fails
    problem = IOError.new("disk full")
    saved = []
    @app = GPUI::Windows.new
    @app.window(on_system_event: ->(_) { raise problem }) { |ui| ui.text("x") }
    @app.window(on_system_event: ->(event) { saved << event }) { |ui| ui.text("x") }
    @app.window { |ui| ui.text("x") }
    3.times { |i| @app.open(i + 1, i) }
    _, err = capture_io { assert_same problem, assert_raises(IOError) { @app.quit } }
    assert_equal [:quit], saved
    # AppKit ends the process before GPUI.run could raise.
    RUBY_PLATFORM.include?("darwin") ? assert_includes(err, "disk full") : assert_empty(err)
  end

  # allium:GPUI/QuitNotice
  def test_a_broken_error_stream_does_not_stop_the_notice
    problem = IOError.new("disk full")
    saved = []
    @app = GPUI::Windows.new
    @app.window(on_system_event: ->(_) { raise problem }) { |ui| ui.text("x") }
    @app.window(on_system_event: ->(event) { saved << event }) { |ui| ui.text("x") }
    2.times { |i| @app.open(i + 1, i) }
    reader, writer = IO.pipe
    reader.close
    original, $stderr = $stderr, writer
    begin
      assert_same problem, assert_raises(IOError) { @app.quit }
    ensure
      $stderr = original
      writer.close
    end
    assert_equal [:quit], saved
  end

  # allium:GPUI/Keystrokes
  def test_keystrokes_reach_the_owning_window
    seen = []
    @app = GPUI::Windows.new
    2.times { |i| @app.window(on_keystroke: ->(event) { seen << [i, event] }) { |ui| ui.text("x") } }
    @app.window { |ui| ui.text("x") }
    assert JSON.parse(@app.frames.first).dig("window", "observe_keys")
    refute JSON.parse(@app.frames.last).fetch("window").key?("observe_keys")
    3.times { |i| @app.open(i + 1, i) }
    assert @app.keystroke(2, "k", 8)
    refute @app.keystroke(3, "k", 8)
    index, event = seen.fetch(0)
    assert_equal [1, :key_down, "k", true, false, false], [index, event.kind, event.key, event.platform, event.shift, event.repeat]
    assert_equal 1, seen.size
    assert_raises(TypeError) { GPUI::Session.new(on_keystroke: true) {} }
  end

  # allium:GPUI/Keystrokes
  def test_driver_keystroke_rebuilds
    last = GPUI.state("none")
    @driver = GPUI::Testing::Driver.new(on_keystroke: ->(event) { last.value = "#{event.key} #{event.shift}" }) { |ui| ui.text(last.value) }
    assert @driver.keystroke("a", shift: true).text?("a true")
    assert_raises(ArgumentError) { @driver.keystroke("") }
  end

  # allium:GPUI/Environment
  # allium:GPUI/SharedText
  def test_replies
    seen = []
    push = ->(value) { seen << value }
    ask = lambda do
      GPUI.desktop.environment(&push)
      GPUI.desktop.search_text(&push)
      GPUI.desktop.paste_selection(&push)
      assert_raises(ArgumentError) { GPUI.desktop.environment }
      assert_raises(ArgumentError) { GPUI.desktop.search_text }
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    here = GPUI::Environment.new(keyboard_layout: "com.apple.keylayout.ABC", keyboard_name: "ABC", text_scale: 1.5, reduce_motion: false)
    [nil, {}].each { |bad| assert_raises(ArgumentError) { @driver.reply(:environment, bad) } }
    @driver.reply(:environment, here)
    assert_raises(ArgumentError) { @driver.reply(:search_text, 5) }
    @driver.reply(:search_text, "needle")
    @driver.reply(:paste_selection, nil)
    assert_equal [here, "needle", nil], seen
  end

  # allium:GPUI/ApplicationControls
  # allium:GPUI/SharedText
  def test_application_commands
    wires = queued do
      desk = GPUI.desktop
      desk.reduce_motion = true
      desk.cursor_hiding = :typing
      desk.appearance = :dark
      desk.appearance = nil
      desk.dock_icon = false
      desk.search_text = "needle"
      desk.copy_selection("words")
      assert_raises(TypeError) { desk.reduce_motion = nil }
      assert_raises(ArgumentError) { desk.cursor_hiding = :always }
      assert_raises(ArgumentError) { desk.appearance = :blue }
      assert_raises(TypeError) { desk.dock_icon = 1 }
      assert_raises(ArgumentError) { desk.search_text = "" }
    end
    assert_equal [
      {"kind" => "reduce_motion", "value" => true}, {"kind" => "cursor_hiding", "mode" => "typing"},
      {"kind" => "force_appearance", "mode" => "dark"}, {"kind" => "force_appearance", "mode" => nil},
      {"kind" => "dock_icon", "value" => false}, {"kind" => "set_search_text", "text" => "needle"},
      {"kind" => "copy_selection", "text" => "words"}
    ], wires
  end

  # allium:GPUI/ApplicationControls
  def test_other_applications_can_only_be_hidden_on_macos
    queued do
      next if GPUI::WindowFeatures.temporary_hide?

      assert_raises(NotImplementedError) { GPUI.desktop.hide_other_applications }
      assert_raises(NotImplementedError) { GPUI.desktop.show_other_applications }
    end
  end

  # allium:GPUI/WindowControls
  def test_window_commands
    wires = queued do
      desk = GPUI.desktop
      desk.toggle_borderless_fullscreen
      desk.titlebar_double_click
      desk.titlebar_visible = false
      desk.traffic_lights(12, 14)
      desk.background = :blurred
      desk.start_resize(:bottom_right)
      desk.show_window_menu(5, 6)
      assert_raises(TypeError) { desk.titlebar_visible = nil }
      assert_raises(TypeError) { desk.traffic_lights(1.5, 2) }
      assert_raises(ArgumentError) { desk.traffic_lights(-1, 2) }
      assert_raises(ArgumentError) { desk.background = :glass }
      assert_raises(ArgumentError) { desk.start_resize(:middle) }
    end
    assert_equal [
      {"kind" => "toggle_borderless_fullscreen"}, {"kind" => "titlebar_double_click"},
      {"kind" => "titlebar_visible", "value" => false}, {"kind" => "traffic_lights", "x" => 12, "y" => 14},
      {"kind" => "background", "mode" => "blurred"}, {"kind" => "start_resize", "edge" => "bottom_right"},
      {"kind" => "show_window_menu", "x" => 5, "y" => 6}
    ], wires
  end
end
