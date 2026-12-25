require "minitest/autorun"
require "gpui"

class DragTest < Minitest::Test
  def test_transfer_updates_only_target
    received = []
    name = +"사과"
    session = GPUI::Session.new do |ui|
      ui.draggable(name) { |source| source.text("fruit") }
      ui.drop_target(on_drop: ->(item) { received << item }) do |target|
        target.row { |row| row.text(received.last || "empty") }
      end
    end
    source, target = JSON.parse(session.snapshot).fetch("children")
    assert_equal "draggable", source["kind"]
    assert_equal "drop_target", target["kind"]
    refute source.key?("payload")
    name.clear
    name << "new"
    patch = JSON.parse(session.transfer(source.fetch("id"), target.fetch("id"))).fetch("patch")
    assert_equal ["사과"], received
    assert_equal [0, 1], patch.map(&:first)
    assert_equal "사과", patch.dig(1, 1, "child", "children", 0, "children", 0, "content")
    assert_empty JSON.parse(session.transfer(source.fetch("id"), 0)).fetch("patch")
    assert_raises(IndexError) { session.transfer(-1, 0) }
    assert_raises(IndexError) { session.transfer(2, 9) }
    assert_equal 1, received.size
  end

  def test_validation
    GPUI.build do |ui|
      assert_raises(TypeError) { ui.draggable(1) {} }
      assert_raises(ArgumentError) { ui.draggable("a" * 4097) {} }
      assert_raises(ArgumentError) { ui.draggable("\0") {} }
      assert_raises(ArgumentError) { ui.draggable("a") }
      assert_raises(TypeError) { ui.drop_target(on_drop: nil) {} }
      assert_raises(ArgumentError) { ui.drop_target(on_drop: ->(_) {}) }
    end
  end

  # allium:GPUI/WindowDrag
  def test_payloads_reach_other_windows
    windows = GPUI::Windows.new
    GPUI.instance_variable_set(:@windows, windows)
    received = []
    moved = []
    channel = GPUI::DragChannel.new
    card = Object.new
    windows.window { |ui| ui.draggable(card, channel:) { |source| source.text("A") } }
    windows.window do |ui|
      ui.drop_target(channel:, on_drop: ->(item) { received << item }, can_drop: ->(item) { item.equal?(card) }, on_drag_move: ->(event) { moved << event.x },
                     drag_over: ->(_) { GPUI.style(border: "#112233") }) { |target| target.text("B") }
    end
    windows.frames
    windows.open(80, 0)
    windows.open(81, 1)
    # Every update gives targets new numbers, so read the current one.
    lane = -> { JSON.parse(windows.fetch(81).snapshot).fetch("children").fetch(0).fetch("id") }
    assert GPUI.send(:dispatch_drag, 81, "permit", 80, 1, lane.call)
    refute_equal "null", GPUI.send(:dispatch_drag, 81, "highlight", 80, 1, lane.call)
    GPUI.send(:dispatch_drag, 81, "move", 80, 1, lane.call, [3.0, 4.0, 10.0, 10.0])
    GPUI.send(:dispatch_transfer, 80, 81, 1, lane.call)
    assert_equal [[card], [3.0]], [received, moved]
    # The question itself can take the payload away.
    leaving = GPUI::Windows.new
    leaving.window { |ui| ui.draggable("x") { |source| source.text("A") } }
    leaving.window { |ui| ui.drop_target(on_drop: ->(item) { received << item }, can_drop: ->(_) { leaving.close(90); true }) { |target| target.text("B") } }
    leaving.frames
    leaving.open(90, 0)
    leaving.open(91, 1)
    leaving.fetch(91).transfer(1, 0, leaving.find(90))
    assert_equal [card], received
    windows.close(80)
    refute GPUI.send(:dispatch_drag, 81, "permit", 80, 1, lane.call)
    GPUI.send(:dispatch_transfer, 80, 81, 1, lane.call)
    assert_equal [card], received
  ensure
    windows.shutdown
    GPUI.instance_variable_set(:@windows, nil)
    GPUI.instance_variable_set(:@callback_error, nil)
  end

  def test_route_and_exception
    windows = GPUI::Windows.new
    GPUI.instance_variable_set(:@windows, windows)
    expected = StandardError.new("original")
    windows.window do |ui|
      ui.draggable("a") { |source| source.text("A") }
      ui.drop_target(on_drop: ->(_) { raise expected }) { |target| target.text("B") }
    end
    windows.frames
    windows.open(81, 0)
    assert_equal({ "patch" => [] }, JSON.parse(GPUI.send(:dispatch_transfer, 80, 81, 1, 0)), "window 80 is closed")
    assert_same expected, assert_raises(StandardError) { GPUI.send(:dispatch_transfer, 81, 81, 1, 0) }
    assert_same expected, GPUI.instance_variable_get(:@callback_error)
  ensure
    windows.shutdown
    GPUI.instance_variable_set(:@windows, nil)
    GPUI.instance_variable_set(:@callback_error, nil)
  end
end
