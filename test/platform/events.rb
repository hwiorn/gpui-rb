# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class PlatformEventsTest < Minitest::Test
  # allium:GPUI/ResponsiveWindow
  def test_real_bounds_observer_receives_the_viewport
    sizes = []
    GPUI.run(on_resize: ->(w, h) { sizes << [w, h] }) { |ui| ui.button("Ready") {} }
    assert_equal 2, sizes.size
    assert sizes.first.all?(&:positive?)
    assert_equal [435, 278], sizes.last
  end

  def test_resize_errors_keep_the_original_identity
    original = RangeError.new("resize failure")
    error = assert_raises(RangeError) do
      GPUI.run(on_resize: ->(w, _) { raise original if w == 435 }) do |ui|
        ui.button("Not reached") { flunk "after failed resize" }
      end
    end
    assert_same original, error
  end

  # allium:GPUI/Media
  def test_silent_preview_frame_decodes_in_native_image_backend
    pixels = "\x55".b * (320 * 180 * 3)
    header = "BM" + [54 + pixels.bytesize, 0, 54, 40, 320, 180, 1, 24, 0, pixels.bytesize, 0, 0, 0, 0].pack("V6v2V6")
    assert_equal [320, 180, 85, 255], GPUI.test_video_frame((header + pixels).unpack1("H*"))
    assert_raises(ArgumentError) { GPUI.test_video_frame("0000") }
  end

  # allium:GPUI/Notifications
  def test_system_notification_replacement_and_window_action
    seen = []
    action = lambda do
      GPUI.desktop.system_notification("A", tag: "work") { flunk "old callback" }
      GPUI.desktop.system_notification("B", tag: "work", actions: {"open" => "Open", "archive" => "Archive"}) { |id| seen << id }
      GPUI.desktop.system_notification("Removed", tag: "other") { flunk "dismissed" }
      GPUI.desktop.dismiss_notification("other")
    end
    GPUI.run(app_id: "org.example.simulation", app_name: "Sim", on_open: action) { |ui| ui.button("Ready") {} }
    assert_equal ["open"], seen
  end

  # allium:GPUI/DesktopActions
  def test_pick_save_and_confirm_on_in_memory_platform
    seen = {}
    action = lambda do
      GPUI.desktop.choose_paths(multiple: true) { |paths| seen[:picked] = paths }
      GPUI.desktop.save_path(directory: "/mock", name: "new.rb") { |path| seen[:saved] = path }
      GPUI.desktop.prompt("Record?", buttons: %w[Back OK]) { |index| seen[:answer] = index }
    end
    GPUI.run(on_open: action) { |ui| ui.button("Ready") {} }
    assert_equal({picked: ["/mock/一", "/mock/two"], saved: "/mock/new.rb", answer: 1}, seen)
  end

  # allium:GPUI/DropFiles
  def test_file_drop_uses_real_native_to_ruby_dispatch
    files = []
    GPUI.run do |ui|
      ui.file_drop(on_drop: ->(paths) { files.concat(paths) }) { |x| x.text("Drop files") }
      ui.button("OK") {}
    end
    assert_equal ["/mock/dropped.txt"], files
  end

  # allium:GPUI/DesktopActions
  def test_clipboard_loopback_uses_test_platform_and_ruby_thread
    seen = []
    action = lambda do
      GPUI.desktop.copy("한글 🦀")
      GPUI.desktop.paste { |text| seen << [text, Thread.current] }
    end
    GPUI.run(on_open: action) { |ui| ui.button("OK") {} }
    assert_equal [["한글 🦀", Thread.current]], seen
  end

  def test_paste_exception_survives_the_native_tick
    problem = IOError.new("clipboard failure")
    caught = assert_raises(IOError) do
      GPUI.run(on_open: -> { GPUI.desktop.paste { raise problem } }) do |ui|
        ui.button("not reached") { flunk "activation after failure" }
      end
    end
    assert_same problem, caught
  end

  def test_tick_delivers_before_activation_and_updates_the_handler_table
    status = GPUI.state("waiting")
    observed = []
    GPUI.run(on_open: -> { GPUI.tasks.after(0) { status.value = "ready" } }) do |ui|
      captured = status.value
      ui.button(captured) { observed << captured }
    end
    assert_equal ["ready"], observed
  end

  def test_timer_failure_is_raised_before_activation
    failure = IOError.new("timed failure")
    error = assert_raises(IOError) do
      GPUI.run(on_open: -> { GPUI.tasks.after(0) { raise failure } }) do |ui|
        ui.button("no") { flunk "must not activate" }
      end
    end
    assert_same failure, error
  end

  def test_routes_and_updates
    calls = []
    first = GPUI.state("first")
    second = GPUI.state("second")
    GPUI.windows do |app|
      app.window do |ui|
        ui.button("One") { calls << 1; first.value = "changed" }
        ui.text(first.value)
      end
      app.window do |ui|
        ui.button("Two") { calls << 2; second.value = "updated" }
        ui.text(second.value)
      end
    end
    assert_equal [2, 1], calls
    assert_equal "changed", first.value
    assert_equal "updated", second.value
  end

  def test_error_preserves_identity_and_stops_dispatch
    original = ArgumentError.new("from callback")
    called = false
    error = assert_raises(ArgumentError) do
      GPUI.windows do |app|
        app.window { |ui| ui.button("Do not invoke") { called = true } }
        app.window { |ui| ui.button("Fail") { raise original } }
      end
    end
    assert_same original, error
    refute called
  end
end

class PlatformPointerTest < Minitest::Test
  def drive_pointer(&block)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_pointer(frames) }
    GPUI.run(&block)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_relative_pointer_events
    events = []
    record = ->(e) { events << [e.kind, e.x, e.y, e.button, e.shift] }
    drive_pointer do |ui|
      ui.canvas(width: 200, height: 10) {}
      ui.interactive(style: GPUI.style(width: 200, height: 100),
                     on_press: record, on_move: record, on_release: record) do |area|
        area.canvas(width: 200, height: 100) {}
      end
    end
    assert_equal [[:press, 82.0, 10.0, :left, true], [:move, 92.0, 10.0, :left, true],
                  [:move, 112.0, 10.0, :left, true], [:release, 112.0, 10.0, :left, true]], events
  end

  def test_drag_divider_keeps_grab_offset
    position = GPUI.state(80)
    drive_pointer do |ui|
      ui.split(position, width: 240, height: 100) do |split|
        split.canvas(width: 20, height: 20) {}
        split.canvas(width: 20, height: 20) {}
      end
    end
    assert_equal 110, position.value
  end
end
