# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class InputAndPlatformTest < Minitest::Test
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

  def pointer
    GPUI::InputState.new(x: 4, y: -2, shift: true, alt: false, control: false, platform: false, capslock: false,
                         keyboard: true, hovered: true, dragging: false, pending_keys: ["ctrl-k"])
  end

  def linux
    GPUI::PlatformInfo.new(os: "linux", compositor: "Wayland", auto_hide_scrollbars: false, mixed_paths: false,
                           text_rendering: :grayscale, window_controls: %i[minimize maximize],
                           buttons: { left: [:close], right: [] }, gpu: "Mock GPU")
  end

  # allium:GPUI/Visibility
  def test_visibility_reaches_the_owning_window
    seen = []
    @app = GPUI::Windows.new
    2.times { |i| @app.window(on_visibility: ->(visible) { seen << [i, visible] }) { |ui| ui.text("x") } }
    @app.window { |ui| ui.text("x") }
    assert JSON.parse(@app.frames.first).dig("window", "observe_visibility")
    refute JSON.parse(@app.frames.last).fetch("window").key?("observe_visibility")
    3.times { |i| @app.open(i + 1, i) }
    assert @app.visibility(2, false)
    refute @app.visibility(2, false), "the same state is reported once"
    refute @app.visibility(3, false)
    assert_equal [[1, false]], seen
    assert_raises(TypeError) { GPUI::Session.new(on_visibility: true) {} }
  end

  # allium:GPUI/KeyIntercept
  def test_only_true_consumes_a_key
    answers = [true, false, nil, "yes"]
    keys = []
    @app = GPUI::Windows.new
    @app.window(on_key_intercept: ->(event) { keys << event.key; answers.shift }) { |ui| ui.text("x") }
    @app.window { |ui| ui.text("x") }
    assert JSON.parse(@app.frames.first).dig("window", "observe_intercept")
    2.times { |i| @app.open(i + 1, i) }
    assert_equal [true, false, false, false], %w[a b c d].map { |key| @app.key_intercept(1, key, 0) }
    refute @app.key_intercept(2, "a", 0)
    assert_equal %w[a b c d], keys
    assert_raises(TypeError) { GPUI::Session.new(on_key_intercept: true) {} }
  end

  # allium:GPUI/KeyIntercept
  # allium:GPUI/Visibility
  # allium:GPUI/MissingText
  def test_driver_reports_input_events
    seen = []
    @driver = GPUI::Testing::Driver.new(
      on_visibility: ->(visible) { seen << visible },
      on_key_intercept: ->(event) { event.key == "escape" },
      on_missing_text: ->(characters) { seen << characters }
    ) { |ui| ui.text("x") }
    @driver.visible(false).missing_text(["\u{10FFFF}"])
    assert @driver.intercept("escape")
    refute @driver.intercept("k", platform: true)
    assert_equal [false, ["\u{10FFFF}"]], seen
    assert_raises(TypeError) { @driver.visible(nil) }
    assert_raises(ArgumentError) { @driver.intercept("") }
    assert_raises(ArgumentError) { @driver.missing_text([]) }
  end

  # allium:GPUI/InputState
  # allium:GPUI/PlatformInfo
  # allium:GPUI/TabState
  def test_replies_are_typed
    seen = []
    @driver = GPUI::Testing::Driver.new(on_open: lambda {
      GPUI.desktop.input_state { |state| seen << state }
      GPUI.desktop.platform { |info| seen << info }
      2.times { GPUI.desktop.tabs { |titles| seen << titles } }
    }) { |ui| ui.text("x") }
    @driver.reply(:input_state, pointer).reply(:platform, linux).reply(:tabs, %w[one two]).reply(:tabs, nil)
    assert_equal [pointer, linux, %w[one two], nil], seen
  end

  # allium:GPUI/InputState
  # allium:GPUI/PlatformInfo
  def test_replies_reject_other_values
    @driver = GPUI::Testing::Driver.new(on_open: -> { GPUI.desktop.input_state { |_| } }) { |ui| ui.text("x") }
    [nil, {}, linux].each { |value| assert_raises(ArgumentError) { @driver.reply(:input_state, value) } }
    assert_raises(ArgumentError) { queued { GPUI.desktop.platform } }
  end

  # allium:GPUI/PointerCommands
  # allium:GPUI/TextRendering
  # allium:GPUI/TabState
  def test_commands_are_encoded
    sent = queued do
      GPUI.desktop.cancel_drag
      GPUI.desktop.start_move
      GPUI.desktop.input_region = [[0, 1, 20, 30]]
      GPUI.desktop.input_region = []
      GPUI.desktop.input_region = nil
      GPUI.desktop.text_rendering = :grayscale
      GPUI.desktop.tab_group = "notes"
      GPUI.desktop.tab_group = nil
    end
    assert_equal [
      { "kind" => "cancel_drag" }, { "kind" => "start_move" },
      { "kind" => "input_region", "areas" => [[0, 1, 20, 30]] }, { "kind" => "input_region", "areas" => [] },
      { "kind" => "input_region", "areas" => nil }, { "kind" => "text_rendering", "mode" => "grayscale" },
      { "kind" => "tab_group", "name" => "notes" }, { "kind" => "tab_group", "name" => nil }
    ], sent
  end

  # allium:GPUI/PointerCommands
  # allium:GPUI/TextRendering
  def test_bad_values_are_rejected_before_queueing
    sent = queued do
      assert_raises(ArgumentError) { GPUI.desktop.text_rendering = :sharp }
      assert_raises(TypeError) { GPUI.desktop.input_region = "all" }
      assert_raises(TypeError) { GPUI.desktop.input_region = [[0, 0, 1.5, 1]] }
      assert_raises(ArgumentError) { GPUI.desktop.input_region = [[0, 0, 1]] }
      assert_raises(ArgumentError) { GPUI.desktop.input_region = [[0, 0, 0, 1]] }
      assert_raises(ArgumentError) { GPUI.desktop.input_region = [[0, 0, 1, 1]] * 257 }
      assert_raises(ArgumentError) { GPUI.desktop.tab_group = "" }
    end
    assert_empty sent
  end

  # allium:GPUI/NewCredential
  def test_a_credential_can_refuse_replacement
    sent = queued do
      GPUI.desktop.store_credential("https://a.example", "me", "s") { |_| }
      GPUI.desktop.store_credential("https://a.example", "me", "s", replace: false) { |_| }
      assert_raises(TypeError) { GPUI.desktop.store_credential("https://a.example", "me", "s", replace: nil) { |_| } }
    end
    assert_equal [true, false], sent.map { |command| command.fetch("replace") }
  end

  # allium:GPUI/MissingText
  def test_missing_text_reaches_every_window_that_asked
    seen = []
    @app = GPUI::Windows.new
    2.times { |i| @app.window(on_missing_text: ->(characters) { seen << [i, characters] }) { |ui| ui.text("x") } }
    @app.window { |ui| ui.text("x") }
    3.times { |i| @app.open(i + 1, i) }
    assert @app.missing_text(["\u{10FFFF}"])
    assert_equal [[0, ["\u{10FFFF}"]], [1, ["\u{10FFFF}"]]], seen
    assert_raises(TypeError) { GPUI::Session.new(on_missing_text: true) {} }
  end
end
