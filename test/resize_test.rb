# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class ResizeTest < Minitest::Test
  def test_native_event_names_are_unique_and_have_a_ruby_target
    handlers = Dir["lib/gpui/*.rb"].flat_map { |path| File.read(path).scan(/^  def self\.(dispatch_\w+)/).flatten }
    calls = Dir["ext/gpui/src/*.rs"].flat_map { |path| File.read(path).scan(/"(dispatch_\w+)"/).flatten }
    assert_empty handlers.tally.select { |_, count| count > 1 }
    assert_includes calls, "dispatch_resize"
    assert_includes calls, "dispatch_viewport"
    assert_empty calls.uniq - handlers
  end

  # allium:GPUI/ResponsiveWindow
  def test_opt_in_resize_is_routed_deduplicated_and_schedules_render
    widths = [GPUI.state(640), GPUI.state(640)]
    events = []
    app = GPUI::Windows.new
    2.times do |index|
      callback = lambda do |width, height|
        events << [index, width, height]
        widths.fetch(index).value = width
        GPUI.desktop.title = "#{width} × #{height}"
      end
      app.window(on_resize: callback) { |ui| ui.text(widths.fetch(index).value.to_s) }
    end
    assert JSON.parse(app.frames.first).dig("window", "observe_size")
    assert_empty events
    app.open(19, 0)
    app.open(23, 1)
    app.resize(23, 480, 600)
    app.resize(23, 480, 600)
    assert_equal [[1, 480, 600]], events
    assert_equal "480", JSON.parse(app.poll.to_h.fetch(23)).dig("patch", 0, 1, "content")
    assert_equal "480 × 600", JSON.parse(app.effects.to_h.fetch(23)).fetch("text")
    refute app.busy?
    app.close(23)
    app.resize(23, 900, 700)
    app.resize(19, 480, 600)
    assert_equal [[1, 480, 600], [0, 480, 600]], events
  ensure
    app&.shutdown
  end

  def test_resize_is_disabled_by_default_and_requires_a_callable
    refute JSON.parse(GPUI::Session.new {}.snapshot).fetch("window").key?("observe_size")
    assert_raises(TypeError) { GPUI::Session.new(on_resize: 123) {} }
  end
end
