require "gpui"
require "minitest/autorun"

class InteractiveTest < Minitest::Test
  def test_route_and_coordinates
    calls = []
    windows = GPUI::Windows.new
    2.times do |index|
      windows.window do |ui|
        ui.interactive(on_press: ->(e) { calls << [index, e] }) { |area| area.text("Hit") }
      end
    end
    frame = JSON.parse(windows.frames.last)
    id = frame.fetch("children").first.fetch("id")
    windows.open(7, 1)
    windows.fetch(7).pointer(id, "press", [4.5, 7.0, 0.0, 0.0], "right", 5)
    assert_equal 1, calls.length
    index, event = calls.first
    assert_equal 1, index
    assert_equal [4.5, 7.0, :right, :press], [event.x, event.y, event.button, event.kind]
    assert event.shift
    assert event.control
    refute event.alt
    refute event.platform
    assert_predicate event, :frozen?
  end

  def test_wheel_and_silent_move
    calls = []
    session = GPUI::Session.new do |ui|
      ui.interactive(on_wheel: ->(e) { calls << [e.delta_x, e.delta_y] }) { |area| area.text("Wheel") }
    end
    id = JSON.parse(session.snapshot).dig("children", 0, "id")
    assert_nil session.pointer(id, "move", [0.0] * 4, nil, 0)
    assert_empty calls
    session.pointer(id, "wheel", [3.0, 1.0, -1.0, 24.5], nil, 0)
    assert_equal [[-1.0, 24.5]], calls
  end

  def test_tracked_move_and_release_error
    state = GPUI.state(0.0)
    move = ->(ev) { state.value = ev.x }
    release = ->(_) { raise IOError, "failure" }
    session = GPUI::Session.new do |ui|
      ui.interactive(on_move: move, on_release: release) do |area|
        area.text(state.value.to_s)
      end
    end
    session.snapshot
    session.start
    assert_nil session.pointer(0, "move", [0.0] * 4, nil, 0)
    update = session.pointer(0, "move", [7.0, 0.0, 0.0, 0.0], nil, 0)
    assert_equal "7.0", JSON.parse(update).dig("patch", 0, 1, "child", "children", 0, "content")
    assert_raises(IOError) { session.pointer(0, "release", [0.0] * 4, "left", 0) }
  ensure
    session.close
  end

  def test_invalid
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.interactive {} }
      assert_raises(TypeError) { ui.interactive(on_move: true) {} }
      assert_raises(ArgumentError) { ui.button("Face", appearance: ->(area) { area.interactive(on_press: ->(_) {}) {} }) {} }
    end
  end

  # allium:GPUI/Notifications allium:GPUI/PointerEvents
  def test_move_delivers_a_notice_even_without_a_state_write
    on_move = ->(event) { GPUI.desktop.notify("Hover", duration: 60) if event.x > 0 }
    session = GPUI::Session.new do |ui|
      ui.interactive(on_move:) { |area| area.text("Target") }
    end
    now = 0
    session.instance_variable_set(:@tasks, GPUI::Tasks.new(clock: -> { now }))
    id = JSON.parse(session.snapshot).dig("children", 0, "id")
    session.start
    assert_nil session.pointer(id, "move", [0.0] * 4, nil, 0)
    update = session.pointer(id, "move", [1.0, 2.0, 0.0, 0.0], nil, 0)
    refute_nil update
    assert_equal "Hover", JSON.parse(update).dig("replace", "notice", "text")
    now = 30
    assert_nil session.pointer(id, "move", [2.0, 2.0, 0.0, 0.0], nil, 0)
    now = 61
    assert_nil session.poll
    now = 91
    refute JSON.parse(session.poll).fetch("replace").key?("notice")
    refute session.busy?
    assert_empty session.drain_effects
  ensure
    session&.close
  end
end
