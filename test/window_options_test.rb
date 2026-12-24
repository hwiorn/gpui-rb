# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class WindowOptionsTest < Minitest::Test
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

  # allium:GPUI/OpeningOptions
  def test_opening_options_are_encoded
    features = GPUI::WindowFeatures.new(maximized: true, display_p3: true, traffic_lights: [12, 14], frame_rates: { inactive: 5, low_power: :display })
    assert_equal({ maximized: true, display_p3: true, traffic_lights: [12, 14], frame_rates: { inactive: 5, low_power: 0 } },
                 features.to_h.slice(:maximized, :display_p3, :traffic_lights, :frame_rates))
    assert_empty GPUI::WindowFeatures.new.to_h.keys & %i[maximized display_p3 traffic_lights frame_rates]
  end

  # allium:GPUI/OpeningOptions
  def test_contradictory_opening_options_are_rejected
    [{ maximized: 1 }, { display_p3: nil }, { traffic_lights: [1] }, { traffic_lights: [-1, 0] }, { traffic_lights: [1, 1], titlebar: :hidden },
     { frame_rates: {} }, { frame_rates: { idle: 5 } }, { frame_rates: { inactive: 0 } }, { frame_rates: { inactive: 1001 } }, { frame_rates: 5 }].each do |bad|
      assert_raises(ArgumentError, TypeError, bad.inspect) { GPUI::WindowFeatures.new(**bad) }
    end
    assert_raises(ArgumentError) { GPUI::Session.new(fullscreen: true, features: GPUI::WindowFeatures.new(maximized: true)) {} }
  end

  # allium:GPUI/SavedWindow
  # allium:GPUI/ClientFrame
  # allium:GPUI/PromptRoles
  # allium:GPUI/ClipboardNote
  def test_commands_are_encoded
    sent = queued do
      desktop = GPUI.desktop
      desktop.window_state { |_| }
      desktop.restore_window_state("\0\xFF".b)
      desktop.decorations = :client
      desktop.client_inset = 8
      desktop.client_corners = [1, 2, 3, 4]
      desktop.client_corners = 6
      desktop.exclusive_zone = -1
      desktop.prompt("Save?", buttons: ["Save", "Discard", "Keep editing"], default: 0, cancel: 2)
      desktop.copy("text", metadata: "row 4")
      desktop.paste_metadata { |_| }
    end
    assert_equal [
      { "kind" => "window_state" }, { "kind" => "restore_window_state", "state" => "00ff" }, { "kind" => "decorations", "mode" => "client" },
      { "kind" => "client_inset", "value" => 8 }, { "kind" => "client_corners", "radii" => [1, 2, 3, 4] }, { "kind" => "client_corners", "radii" => [6, 6, 6, 6] },
      { "kind" => "exclusive_zone", "value" => -1 },
      { "kind" => "prompt", "message" => "Save?", "level" => "info", "buttons" => ["Save", "Discard", "Keep editing"], "detail" => nil, "default" => 0, "cancel" => 2 },
      { "kind" => "copy", "text" => "text", "metadata" => "row 4" }, { "kind" => "paste_metadata" }
    ], sent
  end

  # allium:GPUI/ClientFrame
  # allium:GPUI/PromptRoles
  def test_bad_commands_are_rejected_before_queueing
    sent = queued do
      desktop = GPUI.desktop
      [-> { desktop.restore_window_state("") }, -> { desktop.restore_window_state(nil) }, -> { desktop.decorations = :none }, -> { desktop.client_inset = -1 },
       -> { desktop.client_corners = [1, 2] }, -> { desktop.exclusive_zone = -2 }, -> { desktop.prompt("x", buttons: ["A"], default: 1) },
       -> { desktop.prompt("x", buttons: %w[A B], default: 0, cancel: 0) }, -> { desktop.prompt("x", buttons: ["A"], cancel: -1) },
       -> { desktop.window_state }, -> { desktop.paste_metadata }].each { |call| assert_raises(ArgumentError, TypeError) { call.call } }
    end
    assert_empty sent
  end

  # allium:GPUI/SavedWindow
  # allium:GPUI/WindowDetails
  # allium:GPUI/ClipboardNote
  def test_replies_are_typed
    seen = []
    @driver = GPUI::Testing::Driver.new(on_open: lambda {
      2.times { GPUI.desktop.window_state { |state| seen << state } }
      GPUI.desktop.paste_metadata { |note| seen << note }
    }) { |ui| ui.text("x") }
    @driver.reply(:window_state, "\0\xFF".b).reply(:window_state, nil).reply(:paste_metadata, "row 4")
    assert_equal ["\0\xFF".b, nil, "row 4"], seen
    here = GPUI::WindowInfo.new(x: 1, y: 2, width: 3, height: 4, scale_factor: 2.0, display: 0, active: true, fullscreen: false, maximized: false, appearance: :dark)
    assert_equal [nil, false, false, false], [here.refresh_rate, here.tab_bar, here.prompting, here.accessible]
  end

  # allium:GPUI/WindowChanges
  def test_driver_reports_window_changes
    seen = []
    @driver = GPUI::Testing::Driver.new(on_system_event: ->(event) { seen << event }) { |ui| ui.text("x") }
    names = %i[window_display button_layout pending_keys]
    names.each { |name| @driver.system_event(name) }
    assert_equal names, seen
  end

  # allium:GPUI/KeyChords
  def test_scopes_accept_chords
    build = ->(stroke) { GPUI::Session.new { |ui| ui.event_scope(key: :one, on_event: ->(_) {}, bubble: [:action], bindings: { stroke => "save" }) { |area| area.text("x") } }.snapshot }
    scope = JSON.parse(build.call("ctrl-k ctrl-s")).fetch("children").first
    assert_equal({ "ctrl-k ctrl-s" => "save" }, scope.fetch("bindings"))
    normal = { "shift-ctrl-k" => "ctrl-shift-k", "cmd-," => "cmd-,", "ctrl--" => "ctrl--", "-" => "-", "?" => "?", "f12 space" => "f12 space", "back" => "back", "ctrl-copy" => "ctrl-copy" }
    normal.each { |given, wire| assert_equal [wire], JSON.parse(build.call(given)).fetch("children").first.fetch("bindings").keys }
    ["ctrl-k  s", " a", "a ", "", "a b c d e", "tab a", "a tab", "shift-1", "shift-?", "super-k", "control-k", "cmd-", "--", "ctrl-ctrl-k", "K", "entr"].each { |bad| assert_raises(ArgumentError, bad) { build.call(bad) } }
  end

  # allium:GPUI/KeyChords
  def test_bindings_that_hide_each_other_are_rejected
    build = lambda do |*strokes|
      GPUI::Session.new { |ui| ui.event_scope(key: :one, on_event: ->(_) {}, bubble: [:action], bindings: strokes.to_h { |stroke| [stroke, "save"] }) { |area| area.text("x") } }.snapshot
    end
    [["ctrl-k", "ctrl-k s"], ["shift-ctrl-k", "ctrl-shift-k s"], ["ctrl-shift-k", "shift-ctrl-k"]].each { |pair| assert_raises(ArgumentError, pair.inspect) { build.call(*pair) } }
    assert build.call("ctrl-k s", "ctrl-k o", "ctrl-l")
  end

  # allium:GPUI/CommandListing
  # allium:GPUI/ServicesMenu
  def test_commands_list_their_shortcuts_and_services
    commands = GPUI::Commands.new.register(:save, shortcut: "shift-cmd-s") {}.register(:open, shortcut: "cmd-o") {}
    assert_equal({ save: "cmd-shift-s", open: "cmd-o" }, commands.shortcuts)
    assert_predicate commands.shortcuts, :frozen?
    commands.menu("App") { |menu| menu.item("Save", :save).services }
    assert_equal({ kind: :services, title: "Services" }, commands.menus.first.fetch(:items).last)
    assert_empty GPUI::Menu.disabled_shortcuts(commands.menus)
  end
end
