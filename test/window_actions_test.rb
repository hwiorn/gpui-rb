# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

class WindowActionsTest < Minitest::Test
  def teardown
    @app&.shutdown
    @windows&.each(&:close)
  end

  # allium:GPUI/WindowControls
  def test_resize_validates_at_the_owner_and_keeps_requests_on_the_right_window
    @app = GPUI::Windows.new
    @app.window { |ui| ui.button("Resize") { GPUI.desktop.resize(1, 65_535) } }
    @app.window(on_open: -> { GPUI.desktop.resize(380, 220) }) { |ui| ui.text("Other") }
    @app.frames
    @app.open(53, 0)
    @app.open(27, 1)
    @app.fetch(53).update(0)
    assert_equal [[53, {kind: "resize", width: 1, height: 65_535}],
                  [27, {kind: "resize", width: 380, height: 220}]], effects
    assert_empty effects
  end

  def test_invalid_resize_requests_never_reach_the_bridge
    @app = GPUI::Windows.new
    width, height = 42, 24
    @app.window { |ui| ui.button("Resize") { GPUI.desktop.resize(width, height) } }
    @app.frames
    @app.open(13, 0)
    [[0, 1], [2, -1], [2, 65_536], [65_536, 1], [2.0, 1], [1, "2"], [nil, 4]].each do |pair|
      width, height = pair
      assert_raises(TypeError, ArgumentError) { @app.fetch(13).update(0) }
      assert_empty effects
    end
  end

  def test_hide_is_an_explicit_request_on_supported_hosts_and_requires_an_open_owner
    client = nil
    @app = GPUI::Windows.new
    @app.window(on_open: -> { client = GPUI.desktop }) do |ui|
      ui.button("Hide") { GPUI.desktop.hide_application }
    end
    @app.frames
    @app.open(37, 0)
    assert_empty effects
    if GPUI::WindowFeatures.temporary_hide?
      @app.fetch(37).update(0)
      assert_equal [[37, {kind: "hide_application"}]], effects
    else
      assert_raises(NotImplementedError) { @app.fetch(37).update(0) }
      assert_empty effects
    end
    @app.close(37)
    assert_raises(RuntimeError) { client.resize(80, 90) }
    assert_raises(RuntimeError) { client.hide_application }
  end

  def test_show_is_boolean_and_hidden_windows_require_a_restorable_configuration
    features = GPUI::WindowFeatures
    assert_equal true, features.new.to_h.fetch(:show)
    assert_equal false, features.new(show: false).to_h.fetch(:show)
    [nil, 0, "false"].each { |invalid| assert_raises(TypeError) { features.new(show: invalid) } }
    %i[popup dialog floating layer_shell].each do |kind|
      assert_raises(ArgumentError) { features.new(kind:, show: false) }
    end
    assert_raises(ArgumentError) { features.new(show: false, focus: false) }
  end

  def test_each_child_has_its_own_window_flags_and_custom_titlebar
    root = example
    [
      ["Open normal", {"kind" => "normal"}],
      ["Open popup", {"kind" => "popup"}],
      ["Open floating", {"kind" => "floating"}],
      ["Custom Titlebar", {"titlebar" => "hidden"}],
      ["Unmovable", {"movable" => false, "titlebar" => "hidden"}],
      ["Unresizable", {"resizable" => false}],
      ["Unminimizable", {"minimizable" => false}]
    ].each do |label, expected|
      before = @windows.size
      root.press(label)
      assert_equal before + 1, @windows.size
      child = @windows.last
      opts = settings(child)
      assert_equal [300, 300], opts.fetch("size")
      flags = opts.fetch("features").merge("resizable" => opts.fetch("resizable"))
      assert_equal expected, flags.slice(*expected.keys)
      assert_equal (label == "Custom Titlebar"), child.text?("Custom Titlebar")
      assert_equal [{kind: "close"}], button_effects(child, "Close")
    end
    if GPUI::WindowFeatures.temporary_hide?
      root.press("Invisible")
      assert_equal false, settings(@windows.last).dig("features", "show")
      assert_equal [{kind: "hide_application"}], button_effects(root, "Hide Application")
    else
      assert_raises(ArgumentError) { root.press("Invisible") }
      assert_raises(ArgumentError) { root.press("Hide Application") }
    end
    assert_equal true, settings(root).dig("features", "show")
  end

  def test_nested_dialog_callback_reuses_group_without_overwriting_parent
    root = example
    root.press("Open dialog")
    dialog = @windows.last
    dialog.press("Open Nested Dialog")
    nested = @windows.last
    assert_equal 3, @windows.size
    assert_equal [300, 300], settings(dialog).fetch("size")
    assert_equal [250, 200], settings(nested).fetch("size")
    assert_equal "dialog", settings(nested).dig("features", "kind")
    assert_equal [{kind: "close"}], button_effects(nested, "Confirm")
    assert root.refresh.text?("Nested dialog confirmed")
    assert_equal [{kind: "close"}], button_effects(dialog, "Confirm")
    assert root.refresh.text?("Dialog confirmed")
  end

  def test_resize_uses_observed_bounds_and_custom_prompt_answers_are_reported
    root = example
    root.resize(734, 468)
    assert_equal [{kind: "resize", width: 468, height: 734}], button_effects(root, "Resize")
    assert root.text?("734 × 468")
    root.resize(468, 734)
    assert root.text?("468 × 734")
    assert_equal [{kind: "resize", width: 734, height: 468}], button_effects(root, "Resize")
    root.press("Custom Prompt")
    assert_equal [:prompt], root.pending_requests
    root.reply(:prompt, 1)
    assert root.text?("Cancelled")
  end

  private

  # Inspect unticketed commands before the headless driver deliberately discards them.
  def button_effects(driver, label)
    button = driver.send(:find_control, "button", "label", label, nil)
    refute button.fetch("disabled")
    session = driver.instance_variable_get(:@session)
    session.snapshot(button.fetch("id"))
    session.drain_effects.map { |json| JSON.parse(json, symbolize_names: true) }
  end

  def effects
    @app.effects.map { |route, json| [route, JSON.parse(json, symbolize_names: true)] }
  end

  def settings(driver)
    JSON.parse(driver.snapshot).fetch("window")
  end

  def example
    @windows = GPUI::Testing::Driver.load_windows(File.expand_path("../examples/gpui/window.rb", __dir__))
    assert_equal 1, @windows.size
    @windows.first
  end
end
