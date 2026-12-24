# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class DockMenuTest < Minitest::Test
  def commands(title = "New note", disabled: false)
    GPUI::Commands.new.register(:create, shortcut: "cmd-n") {}.dock_menu { |menu| menu.item(title, :create, disabled:) }
  end

  # allium:GPUI/DockMenu
  def test_dock_menu_is_declared_once_per_group
    app = GPUI::Windows.new
    2.times { app.window(commands: commands) { |ui| ui.text("x") } }
    dock = JSON.parse(app.frames.first).fetch("dock")
    assert_equal [["item", "New note", "cmd-n"]], dock.fetch("items").map { |item| item.values_at("kind", "title", "shortcut") }
    refute JSON.parse(GPUI::Session.new {}.snapshot).key?("dock")
  end

  # allium:GPUI/DockMenu
  def test_windows_must_share_the_dock_menu
    app = GPUI::Windows.new
    app.window(commands: commands) { |ui| ui.text("x") }
    app.window(commands: commands("Other")) { |ui| ui.text("x") }
    assert_raises(ArgumentError) { app.frames }

    app = GPUI::Windows.new
    app.window(commands: commands) { |ui| ui.text("x") }
    app.frames
    app.open(1, 0)
    app.fetch(1).send(:in_window) { assert_raises(ArgumentError) { app.window { |ui| ui.text("x") } } }
  ensure
    app&.shutdown
  end

  def test_invalid_declarations
    assert_raises(ArgumentError) { commands.dock_menu { |menu| menu.item("Again", :create) } }
    assert_raises(ArgumentError) { GPUI::Commands.new.dock_menu {} }
    assert_raises(ArgumentError) { GPUI::Commands.new.dock_menu }
    assert_raises(KeyError) { GPUI::Commands.new.dock_menu { |menu| menu.item("Missing", :missing) } }
  end

  def test_an_enabled_dock_item_keeps_its_shortcut
    shortcuts = ->(set) { JSON.parse(GPUI::Session.new(commands: set) {}.snapshot).fetch("shortcuts") }
    assert_includes shortcuts.call(commands.menu("File") { |menu| menu.item("New", :create, disabled: true) }), "cmd-n"
    refute_includes shortcuts.call(commands(disabled: true)), "cmd-n"
  end
end
