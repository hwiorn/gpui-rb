require "minitest/autorun"
require "gpui"

class CommandsTest < Minitest::Test
  def test_dispatch
    n = 0
    commands = GPUI::Commands.new
    commands.register(:increment, shortcut: "SHIFT-Cmd-i") { n += 1 }
    commands.dispatch(:increment)
    assert_equal 1, n
    session = GPUI::Session.new(commands:) { |ui| ui.text(n.to_s) }
    snapshot = JSON.parse(session.snapshot)
    id = snapshot.fetch("shortcuts").fetch("cmd-shift-i")
    updated = JSON.parse(session.snapshot(id))
    assert_equal "2", updated.fetch("children").first.fetch("content")
    assert_raises(KeyError) { commands.dispatch(:unknown) }
  end

  def test_duplicates_and_invalid_bindings
    commands = GPUI::Commands.new
    commands.register(:save, shortcut: "cmd-shift-s") {}
    assert_raises(ArgumentError) { commands.register(:save, shortcut: "ctrl-s") {} }
    assert_raises(ArgumentError) { commands.register(:other, shortcut: "shift-CMD-S") {} }
    %w[ctrl-ctrl-t cmd-foo shift-q s ctrl-].each do |key|
      assert_raises(ArgumentError) { commands.register(:bad, shortcut: key) {} }
    end
    assert_raises(ArgumentError) { commands.register(:bad, shortcut: "ctrl-t") }
  end
end
