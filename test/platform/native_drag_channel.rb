# frozen_string_literal: true
# allium:GPUI/ScopeDrag

require "gpui"
require "gpui_test_platform"
raise "memory platform required" unless defined?(GPUI::TEST_PLATFORM) && GPUI::TEST_PLATFORM
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeDragChannelPlatformTest < Minitest::Test
  def test_standalone_middle_click
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_auxiliary(frames) }
    seen = []
    [false, true].each do |disabled|
      GPUI.run do |ui|
        ui.auxiliary(disabled: disabled, on_aux_click: ->(button) { seen << button },
                     on_aux_event: ->(event) { seen << event.click_count },
                     style: GPUI.style(width: 180, height: 70)) { |box| box.text("Tab") }
      end
      assert_equal [:middle, 1], seen
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_preview_text_sizes
    label = GPUI.drag_preview(interactive: true) { |visual| visual.text("Review") }
    card, live = preview_heights(label)
    assert_equal card, live
    _, plain = preview_heights("Review")
    assert_in_delta live.first * 16 / 14.0, plain.first, 1
  end

  def preview_heights(preview)
    original = GPUI.method(:native_run)
    frames = nil
    steps = [[:move, :left, 20, 20], [:down, :left, 20, 20], [:move, :left, 60, 40], [:move, :left, 90, 50]]
    GPUI.define_singleton_method(:native_run) { |json| frames = JSON.parse(test_mouse_trace(json, JSON.generate(steps))) }
    GPUI.run do |ui|
      ui.draggable(Object.new, channel: GPUI::DragChannel.new, preview:,
                   style: GPUI.style(width: 98, height: 60)) { |box| box.text("Card") }
    end
    before, after = [frames.first, frames.last].map { |frame| frame.fetch("glyphs").map { |g| g.fetch("box")[3] } }
    assert_equal [4, 10], [before.size, after.size]
    [before.uniq, (after.tally.to_a - before.tally.to_a).map(&:first)]
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_local_object_drag_and_live_refinement
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_pointer(frames) }
    source = Object.new
    channel = GPUI::DragChannel.new
    seen = []
    moved = []
    styles = []
    GPUI.run do |ui|
      ui.div(group: "lane", display: :row) do |row|
        preview = GPUI.drag_preview(interactive: true) do |visual|
          visual.interactive(on_wheel: ->(_) {}) { |face| face.text("Review") }
        end
        row.draggable(source, channel: channel, preview: preview,
                      style: GPUI.style(width: 98, height: 60)) { |box| box.text("Card") }
        row.drop_target(channel: channel, group: "lane", group_drag_over: GPUI.style(padding: 2),
                        can_drop: ->(value) { value.equal?(source) },
                        drag_over: ->(value) { styles << value; GPUI.style(background: "#dce9ff") },
                        on_drag_move: ->(event) { moved << event.dragged_item },
                        on_drop: ->(value) { seen << value },
                        style: GPUI.style(width: 120, height: 60)) { |box| box.text("Lane") }
      end
    end
    assert_same source, moved.first
    assert_same source, styles.first
    assert_equal [source], seen
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
