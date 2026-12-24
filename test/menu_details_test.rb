# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class MenuDetailsTest < Minitest::Test
  # allium:GPUI/UnboundCommands
  def test_a_command_needs_no_shortcut
    ran = []
    commands = GPUI::Commands.new.register(:wrap) { ran << :wrap }.register(:save, shortcut: "cmd-s") { ran << :save }
    commands.menu("View") { |menu| menu.item("Wrap", :wrap) }
    assert_equal({ wrap: nil, save: "cmd-s" }, commands.shortcuts)
    commands.dispatch(:wrap)
    assert_equal [:wrap], ran
    root = JSON.parse(GPUI::Session.new(commands:) { |ui| ui.text("x") }.snapshot)
    key = root.dig("menus", 0, "items", 0, "shortcut")
    assert root.fetch("shortcuts").key?(key), "the menu can find the command"
    assert_raises(ArgumentError) { commands.register(:wrap) {} }
  end

  # allium:GPUI/ShortcutKeys
  def test_more_keys_are_accepted
    normal = { "f5" => "f5", "Shift-F12" => "shift-f12", "cmd-," => "cmd-,", "cmd--" => "cmd--", "ctrl-alt-enter" => "ctrl-alt-enter", "SHIFT-Cmd-i" => "cmd-shift-i" }
    normal.each { |given, wire| assert_equal({ go: wire }, GPUI::Commands.new.register(:go, shortcut: given) {}.shortcuts) }
    ["a", "shift-a", ",", "enter", "alt-x", "cmd-shift-,", "cmd-shift-1", "ctrl-shift-0", "cmd-tab", "f36", "cmd-", "--", ""].each do |bad|
      assert_raises(ArgumentError, bad) { GPUI::Commands.new.register(:go, shortcut: bad) {} }
    end
  end

  # allium:GPUI/MenuChecks
  # allium:GPUI/EditItems
  def test_items_are_encoded
    commands = GPUI::Commands.new.register(:wrap) {}
    commands.menu("Edit") { |menu| menu.item("Wrap", :wrap, checked: true).item("Again", :wrap).edit(:select_all).edit(:copy, "Copy text") }
    wrap, again, all, copy = commands.menus.first.fetch(:items)
    assert_equal true, wrap.fetch(:checked)
    refute again.key?(:checked)
    assert_equal({ kind: :edit, action: :select_all, title: "Select All" }, all)
    assert_equal "Copy text", copy.fetch(:title)
    assert_raises(ArgumentError) { commands.menu("Bad") { |menu| menu.edit(:find) } }
    assert_raises(TypeError) { commands.menu("Bad") { |menu| menu.item("Wrap", :wrap, checked: nil) } }
  end

  # allium:GPUI/MenuChecks
  def test_checking_is_one_command
    app = GPUI::Windows.new
    app.window(on_open: -> { GPUI.desktop.check_command(:wrap, true); assert_raises(TypeError) { GPUI.desktop.check_command("wrap", true) } }) { |ui| ui.text("x") }
    app.open(1, 0)
    assert_equal [{ "kind" => "check_command", "command" => "wrap", "checked" => true }], app.effects.map { |_, json| JSON.parse(json).except("ticket") }
  ensure
    app&.shutdown
  end
end
