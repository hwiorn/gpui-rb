require "minitest/autorun"
require "gpui"

class DockTest < Minitest::Test
  def test_move_reorder_and_reject_invalid_moves_atomically
    dock = GPUI::Dock.new([%w[A B C], []])
    dock.move("B", to: 0, at: 2)
    assert_equal %w[A C B], dock.tabs(0)
    assert_equal "B", dock.active(0)
    dock.move("B", to: 1)
    assert_equal "A", dock.active(0)
    assert_equal "B", dock.active(1)
    assert_raises(IndexError) { dock.move("A", to: 1, at: 3) }
    assert_raises(IndexError) { dock.move("A", to: -1) }
    assert_raises(KeyError) { dock.move("Z", to: 1) }
    assert_equal %w[A C], dock.tabs(0)
    assert_raises(ArgumentError) { GPUI::Dock.new([["A"], ["A"]]) }
    assert_predicate dock.tabs(0), :frozen?
  end

  def test_native_click_and_drop_bridge
    dock = GPUI::Dock.new([%w[A B], []])
    session = GPUI::Session.new { |ui| ui.dock(dock) { |pane, tab| pane.text("tab:#{tab}") } }
    tree = JSON.parse(session.snapshot)
    tab = tree.dig("children", 0, "children", 0, "children", 0, "children", 1)
    assert_equal "dock_tab", tab.fetch("kind")
    assert_includes session.snapshot(tab.fetch("id")), "tab:B"
    result = session.drop(tab.fetch("dock"), "B", 1, 0)
    assert_includes result, "tab:A"
    assert_includes result, "tab:B"
    assert_equal ["B"], dock.tabs(1)
    assert_raises(KeyError) { session.drop(-1, "B", 0, 0) }
  end
end
