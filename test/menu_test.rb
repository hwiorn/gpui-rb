require "minitest/autorun"
require "gpui"

class MenuTest < Minitest::Test
  def build_commands(&action)
    GPUI::Commands.new.register(:save, shortcut: "Cmd-S", &action)
        .register(:export, shortcut: "ctrl-e") {}
        .menu("File") do |menu|
      menu.item("Save", :save)
      menu.separator
      menu.submenu("More") { |more| more.item("Export", :export, disabled: true) }
    end
  end

  def test_menu_uses_active_window_shortcut_not_first_window_handler_index
    app = GPUI::Windows.new
    calls = []
    app.window(commands: build_commands { calls << :first }) { |ui| ui.button("Other") { calls << :button } }
    app.window(commands: build_commands { calls << :second }) { |ui| ui.text("Other") }
    first, second = app.frames.map { |frame| JSON.parse(frame) }
    assert_equal first["menus"], second["menus"]
    refute_equal first["shortcuts"], second["shortcuts"]
    items = first.fetch("menus").first.fetch("items")
    assert_equal "cmd-s", items.first.fetch("shortcut")
    assert_equal "separator", items[1]["kind"]
    assert items.last.dig("items", 0, "disabled")
    app.open(41, 0)
    app.open(42, 1)
    app.fetch(42).update(second.fetch("shortcuts").fetch(items.first.fetch("shortcut")))
    assert_equal [:second], calls
  end

  def test_shared_callback_keeps_each_shortcut
    handler = proc {}
    commands = GPUI::Commands.new
    commands.register(:save, shortcut: "cmd-s", &handler)
    commands.register(:export, shortcut: "cmd-e", &handler)
    commands.menu("File") { |menu| menu.item("Save", :save) }
    assert_equal "cmd-s", commands.menus.first.fetch(:items).first.fetch(:shortcut)
  end

  def test_shortcut_available_only_if_an_entry_is_enabled_or_command_is_unlisted
    commands = build_commands {}
    commands.register(:unlisted, shortcut: "cmd-u") {}
    snapshot = -> { JSON.parse(GPUI::Session.new(commands:) {}.snapshot).fetch("shortcuts") }
    refute_includes snapshot.call.keys, "ctrl-e"
    assert_includes snapshot.call.keys, "cmd-u"
    commands.menu("Other") { |menu| menu.item("Export", :export) }
    assert_includes snapshot.call.keys, "ctrl-e"
  end

  def test_reject_different_menus
    app = GPUI::Windows.new
    app.window(commands: build_commands {}) {}
    app.window {}
    assert_raises(ArgumentError) { app.frames }
  end

  def test_reject_invalid_entries
    commands = GPUI::Commands.new.register(:save, shortcut: "cmd-s") {}
    assert_raises(KeyError) { commands.menu("File") { |menu| menu.item("Open", :open) } }
    assert_raises(TypeError) { commands.menu("File") { |menu| menu.item("Save", :save, disabled: 1) } }
    assert_raises(ArgumentError) { commands.menu("File") {} }
    assert_raises(ArgumentError) { commands.menu("File") { |menu| menu.item("", :save) } }
    commands.menu("File") { |menu| menu.item("Save", :save) }
    assert_raises(ArgumentError) { commands.menu("File") { |menu| menu.item("Save", :save) } }
  end
end
