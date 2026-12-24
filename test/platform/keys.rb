# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class PlatformKeyboardTest < Minitest::Test
  def test_focus_navigation_skips_disabled_and_key_up_fires_once
    original = GPUI.method(:native_run)
    calls = []
    face = ->(ui) { ui.canvas(width: 64, height: 24) {} }
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab enter tab space shift-tab enter]) }
    GPUI.run do |ui|
      ui.button("First", appearance: face) { calls << :first }
      ui.button("Disabled", appearance: face, disabled: true) { calls << :disabled }
      ui.button("Last", appearance: face) { calls << :last }
    end
    assert_equal %i[first last first], calls
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_cmd_clipboard_and_backspace_undo_restore_caret
    original = GPUI.method(:native_run)
    value = GPUI.state("ab")
    edits = []
    keys = %w[tab cmd-a cmd-c end backspace cmd-z cmd-v cmd-a cmd-x cmd-v]
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, keys) }
    GPUI.run { |ui| ui.input(value, on_change: ->(s) { edits << s }) }
    assert_equal ["a", "ab", "abab", "", "abab"], edits
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_input_shortcuts_respect_focus_and_read_only
    original = GPUI.method(:native_run)
    writable = GPUI.state("alpha")
    source = GPUI.state("한글")
    changes = []
    keys = %w[tab ctrl-a ctrl-x ctrl-z ctrl-y ctrl-v
              tab ctrl-a ctrl-v ctrl-x ctrl-z ctrl-c
              shift-tab ctrl-a ctrl-v ctrl-z ctrl-y]
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, keys) }
    GPUI.run do |ui|
      ui.input(writable, on_change: ->(s) { changes << s })
      ui.input(source, read_only: true, on_change: ->(_) { flunk "read-only edited" })
    end
    assert_equal ["", "alpha", "", "alpha", "한글", "alpha", "한글"], changes
    assert_equal "한글", writable.value
    assert_equal "한글", source.value
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_keyboard_surfaces_keep_focus_and_do_not_capture_tab_or_app_shortcuts
    original = GPUI.method(:native_run)
    keys = %w[tab right enter tab space shift-tab shift-left ctrl-s]
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, keys) }
    events = []
    commands = GPUI::Commands.new
    commands.register(:save, shortcut: "ctrl-s") { events << :saved }
    GPUI.run(commands:) do |ui|
      ui.interactive(on_press: ->(_) { flunk }) { |c| c.text("pointer") }
      2.times do |index|
        collect = ->(e) { events << [index, e.kind, e.key, e.shift, e.control] }
        ui.interactive(on_key_down: collect, on_key_up: collect) { |c| c.text(index.to_s) }
      end
    end
    pairs = [[0, "right"], [0, "enter"], [1, "space"], [0, "left"], [0, "s"]].flat_map do |i, key|
      %i[key_down key_up].map { |kind| [i, kind, key, key == "left", key == "s"] }
    end
    assert_equal pairs, events.grep(Array)
    assert_equal 1, events.count(:saved)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
