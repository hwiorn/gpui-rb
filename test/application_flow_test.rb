# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ApplicationFlowTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  def grabs(node, found = {})
    case node
    when Hash
      found[node["kind"]] = node["grab"] if node["grab"]
      node.each_value { |value| grabs(value, found) }
    when Array then node.each { |value| grabs(value, found) }
    end
    found
  end

  # allium:GPUI/FocusControl
  def test_focus_names_one_control
    text = GPUI.state("")
    session = GPUI::Session.new(on_open: -> { GPUI.desktop.focus(:field) }) do |ui|
      ui.input(text, focus_key: :field)
      ui.input(GPUI.state(""), focus_key: "field")
      ui.button("Go", focus_key: :go) {}
    end
    session.snapshot
    session.start
    assert_equal({ "input" => 1 }, grabs(JSON.parse(session.poll)))
    # The request stays with the control, so a frame that is never drawn cannot lose it.
    assert_equal({ "input" => 1 }, grabs(JSON.parse(session.snapshot)))
    session.send(:in_window) { GPUI.desktop.focus(:go) }
    assert_equal({ "button" => 2 }, grabs(JSON.parse(session.poll).fetch("patch").map(&:last)))
  ensure
    session&.close
  end

  # allium:GPUI/FocusControl
  def test_an_absent_key_is_forgotten
    shown = GPUI.state(false)
    session = GPUI::Session.new(on_open: -> { GPUI.desktop.focus(:later) }) do |ui|
      ui.input(GPUI.state(""), focus_key: :later) if shown.value
      ui.text("x")
    end
    session.snapshot
    session.start
    session.poll
    shown.value = true
    assert_empty grabs(JSON.parse(session.snapshot)), "it must not steal the focus when it appears later"
    session.send(:in_window) do
      assert_raises(ArgumentError) { GPUI.desktop.focus(nil) }
      assert_raises(TypeError) { GPUI.desktop.focus(1.5) }
    end
  ensure
    session&.close
  end

  # allium:GPUI/LazyFocus
  def test_a_late_request_expires
    session = GPUI::Session.new(on_open: -> { GPUI.desktop.focus(:later) }) { |ui| ui.text("x") }
    session.snapshot
    session.start
    session.poll
    lazy = lambda do
      session.instance_variable_set(:@lazy_visuals, true)
      session.send(:grab, :later)
    ensure
      session.instance_variable_set(:@lazy_visuals, nil)
    end
    assert_equal({ grab: 1 }, lazy.call)
    assert_empty session.send(:grab, :later), "only content drawn on demand can be late"
    session.define_singleton_method(:monotonic) { super() + 5 }
    assert_empty lazy.call
  ensure
    session&.close
  end

  # allium:GPUI/FocusControl
  # allium:GPUI/Blur
  def test_blur_replaces_a_focus_request
    session = GPUI::Session.new(on_open: -> { GPUI.desktop.focus(:field); GPUI.desktop.blur }) { |ui| ui.input(GPUI.state(""), focus_key: :field) }
    session.snapshot
    session.start
    root = JSON.parse(session.poll).fetch("replace")
    assert_equal 2, root.fetch("blur")
    assert_empty grabs(root)
  ensure
    session&.close
  end

  # allium:GPUI/FocusControl
  def test_surfaces_and_scopes_can_be_named
    build = lambda do |key|
      session = GPUI::Session.new(on_open: -> { GPUI.desktop.focus(key) }) do |ui|
        ui.interactive(on_key_down: ->(_) {}, focus_key: :surface) { |area| area.text("x") }
        ui.event_scope(key: :scope, focusable: true, bubble: [:press], on_event: ->(_) {}) { |area| area.text("y") }
        ui.event_scope(key: :plain, bubble: [:press], on_event: ->(_) {}) { |area| area.text("z") }
      end
      session.snapshot
      session.start
      grabs(JSON.parse(session.poll))
    ensure
      session&.close
    end
    assert_equal({ "interactive" => 1 }, build.call(:surface))
    assert_equal({ "event_scope" => 1 }, build.call(:scope))
    assert_empty build.call(:plain)
  end

  # allium:GPUI/QuitCommand
  def test_quit_is_a_command
    @app = GPUI::Windows.new
    @app.window(on_open: -> { GPUI.desktop.quit }) { |ui| ui.text("x") }
    @app.open(1, 0)
    assert_equal [{ "kind" => "quit" }], @app.effects.map { |_, json| JSON.parse(json) }
  end

  # allium:GPUI/QuitCommand
  def test_a_failure_during_our_own_quit_is_raised_not_printed
    problem = IOError.new("disk full")
    @app = GPUI::Windows.new
    @app.window(on_system_event: ->(_) { raise problem }) { |ui| ui.text("x") }
    @app.open(1, 0)
    _, err = capture_io { assert_same problem, assert_raises(IOError) { @app.quit(terminating: false) } }
    assert_empty err
  end

  # allium:GPUI/Resident
  def test_reopen_opens_a_window_only_when_none_is_left
    opened = 0
    @app = GPUI::Windows.new(on_reopen: -> { opened += 1; @app.window { |ui| ui.text("again") } })
    @app.window { |ui| ui.text("x") }
    refute @app.reopen, "the first window is still to come"
    @app.frames
    @app.open(1, 0)
    refute @app.reopen
    assert_equal RUBY_PLATFORM.include?("darwin"), @app.close(1)
    assert @app.reopen
    refute @app.reopen, "one window is already on its way"
    assert_equal 1, opened
    index, = @app.take_openings.first
    @app.open(2, index)
    @app.close(2)
    assert_raises(RuntimeError) { @app.window { |ui| ui.text("outside") } }
  end

  # allium:GPUI/Resident
  def test_a_url_without_windows_reopens_and_is_delivered
    seen = []
    @app = GPUI::Windows.new(on_reopen: -> { @app.window(on_open_urls: ->(urls) { seen.concat(urls) }) { |ui| ui.text("again") } })
    @app.window { |ui| ui.text("x") }
    @app.frames
    @app.open(1, 0)
    @app.close(1)
    assert @app.open_urls(["app://one"])
    index, = @app.take_openings.first
    @app.open(2, index)
    assert_equal ["app://one"], seen
    refute GPUI::Windows.new.close(9)
    assert_raises(TypeError) { GPUI::Windows.new(on_reopen: true) }
  end

  # allium:GPUI/PointerCapture
  def test_capture_is_declared
    build = ->(**options) { GPUI::Session.new { |ui| ui.interactive(**options) { |area| area.text("x") } }.snapshot }
    surface = JSON.parse(build.call(on_move: ->(_) {}, capture: true)).fetch("children").first
    assert surface.fetch("capture")
    refute JSON.parse(build.call(on_move: ->(_) {})).fetch("children").first.key?("capture")
    assert_raises(ArgumentError) { build.call(on_wheel: ->(_) {}, capture: true) }
    assert_raises(ArgumentError) { build.call(on_move: ->(_) {}, on_release_out: ->(_) {}, capture: true) }
    assert_raises(TypeError) { build.call(on_move: ->(_) {}, capture: 1) }
  end

  # allium:GPUI/FocusControl
  def test_a_slider_can_be_named
    session = GPUI::Session.new(on_open: -> { GPUI.desktop.focus(:zoom) }) do |ui|
      ui.slider("Zoom", GPUI.state(1), min: 0, max: 5, focus_key: :zoom)
    end
    session.snapshot
    session.start
    assert_match(/"grab":\d/, session.poll)
  ensure
    session&.close
  end

  # allium:GPUI/PointerCapture
  def test_a_capturing_surface_cannot_hold_other_drags
    # A captured press would take the moves these need.
    drags = {
      draggable: ->(area) { area.draggable("card") { |box| box.text("x") } },
      split: ->(area) { area.split(GPUI.state(100), width: 200, height: 100) { |panes| 2.times { panes.text("x") } } },
      dock: ->(area) { area.dock(GPUI::Dock.new([%w[A B]])) { |body, name| body.text(name) } },
      nested: ->(area) { area.scroll(height: 50) { |box| box.draggable("card") { |card| card.text("x") } } }
    }
    drags.each do |name, add|
      session = GPUI::Session.new { |ui| ui.interactive(capture: true, on_move: ->(_) {}) { |area| add.call(area) } }
      assert_raises(ArgumentError, name.to_s) { session.snapshot }
    end
  end
end
