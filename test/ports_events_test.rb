# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

# allium:GPUI/GpuiPorts
class PortsEventsTest < Minitest::Test
  def path(name)
    File.expand_path("../examples/gpui/#{name}.rb", __dir__)
  end

  def example(name)
    @app = GPUI::Testing::Driver.load(path(name))
  end

  def teardown
    @app&.close
  end

  def test_drag_drop
    app = example("drag_drop")
    assert app.text?("Drop items here")
    assert app.drag(2, to: 0).text?("Item 2 · Green")
    assert app.drag(0, to: 0).text?("Item 0 · Blue")
  end

  def test_hello_world
    app = example("hello_world")
    assert app.text?("Hello, World!")
    swatches = JSON.parse(app.snapshot).dig("children", 0, "children", 1, "children")
    assert_equal [0xff0000, 0x00ff00, 0x0000ff, 0xffff00, 0x000000, 0xffffff],
                 swatches.map { |tile| tile.dig("style", "background") }
  end

  def test_mouse_pressure
    app = example("mouse_pressure")
    assert app.text?("Pressure amount: 0.00")
    assert app.press("Try firm press").text?("Pressure stage: 2")
    assert app.key(:key_down, "home", surface: 1).text?("Pressure stage: 0")
    assert app.pressure(0.375, stage: 1).text?("Pressure amount: 0.38")
    assert app.text?("Trackpad input")
    assert app.text?("Pressure stage: 1")
    assert app.pressure(0, stage: 0).text?("Pressure stage: 0")
  end

  def test_move_entity_between_windows
    first, second = GPUI::Testing::Driver.load_windows(path("move_entity_between_windows"))
    first.press("Tick").press("Move to B")
    refute first.text?("Tick")
    assert second.refresh.text?("Ticks: 1")
    assert second.press("Tick").text?("Last tick: B")
    second.press("Move to A")
    assert first.refresh.text?("Moves: 2")
    assert first.text?("Ticks: 2")
    assert first.press("Tick").text?("Last tick: A")
  ensure
    first&.close
    second&.close
  end

  def test_ownership_post
    app = example("ownership_post")
    assert app.press("Post +2").text?("Source: 2")
    assert app.text?("Subscriber: 4")
    assert app.press("Unsubscribe").press("Post +2").text?("Source: 4")
    assert app.text?("Subscriber: 4")
  end

  def test_set_menus
    app = example("set_menus")
    assert app.command(:grid).text?("Grid mode")
    assert app.command(:list).text?("List mode")
    assert app.press("Toggle mode").text?("Grid mode")
    frame = JSON.parse(app.snapshot)
    items = frame.dig("menus", 0, "items")
    assert items.fetch(0).fetch("disabled")
    refute frame.fetch("shortcuts").key?("cmd-u")
    assert_equal %w[list grid], items.fetch(3).fetch("items").map { |entry| entry.fetch("command") }
    session = app.instance_variable_get(:@session)
    session.command(:quit)
    assert_equal ["close"], session.drain_effects.map { |wire| JSON.parse(wire).fetch("kind") }
  end

  def test_system_notifications
    app = example("system_notifications")
    session = app.instance_variable_get(:@session)
    post = lambda do
      button = app.send(:find_control, "button", "label", "Show or replace", nil)
      session.snapshot(button.fetch("id"))
      session.drain_effects.map { |wire| JSON.parse(wire) }
    end
    old = post.call.fetch(0)
    assert_equal "notification", old.fetch("kind")
    dismiss, current = post.call
    assert_equal "dismiss_notification", dismiss.fetch("kind")
    assert_equal old["tag"], dismiss["tag"]
    refute_equal old["tag"], current["tag"]
    session.notification_response(old["tag"], "open")
    assert app.refresh.text?("Requested notification 2")
    session.notification_response(current["tag"], "snooze")
    assert app.refresh.text?("Response 2: snooze")
    session.notification_response(post.call.fetch(0).fetch("tag"), nil)
    assert app.refresh.text?("Response 3: body")
    assert app.press("Show or replace").press("Dismiss").text?("Dismissed notification 4")
  end

  def test_testing
    app = example("testing")
    assert app.press("+").key(:key_down, "down").text?("0")
    assert app.press("−").key(:key_down, "up").text?("0")
    rng = Random.new(82)
    expected = 0
    50.times do
      delta = rng.rand(2).zero? ? 1 : -1
      app.press(delta.positive? ? "+" : "−")
      expected += delta
    end
    assert app.text?(expected.to_s)
    session = app.instance_variable_get(:@session)
    assert app.press("Load").text?(expected.to_s)
    session.poll
    assert app.refresh.text?("100")
    assert app.press("Reload").text?("100")
    session.poll
    assert app.refresh.text?("150")
  end

  def test_toggle_headless
    app = example("toggle_headless")
    run = ->(command) { app.fill("Command", command).submit("Command") }
    assert run.call("create Buy milk").text?("Added task 1")
    assert run.call("open").text?("1. Buy milk")
    refute run.call("close").text?("1. Buy milk")
    assert run.call("create").text?("Added task 2")
    assert run.call("ls").text?("1. Buy milk")
    assert run.call("open").text?("2. Apple")
    assert run.call("open DISPLAY=:0").text?("Unknown command")
  end
end
