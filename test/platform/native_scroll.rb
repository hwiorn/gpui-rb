# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

# allium:GPUI/Viewport
class NativeScrollPlatformTest < Minitest::Test
  def draw(handle, anchor: nil, wheel: nil, axis: :vertical)
    events = []
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) do |frames|
      wheel ? test_wheel(frames, 42, 37, wheel) : test_keys(frames, %w[tab tab])
    end
    GPUI.run do |ui|
      ui.scroll(height: 90, width: 140, handle:, axis:, restrict_scroll_to_axis: true,
                on_scroll: ->(event) { events << event }) do |pane|
        10.times do |i|
          pane.column(style: GPUI.style(height: 30, width: 80)) do |body|
            if anchor && i == 5
              body.scroll_anchor(anchor) { |target| target.text("Target") }
            else
              body.text("Row #{i}")
            end
          end
        end
      end
    end
    refute_empty events
    events
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_item_geometry_is_measured_per_child_not_per_content_wrapper
    handle = GPUI::ScrollHandle.new
    handle.scroll_to_top_of_item(5)
    snapshot = draw(handle).last
    assert_equal 10, snapshot.children_count
    assert_in_delta 90, snapshot.bounds[3], 0.5
    assert_in_delta 30, snapshot.bounds_for_item(4)[3], 0.5
    assert_in_delta 150, snapshot.bounds_for_item(5)[1] - snapshot.bounds[1], 0.5
    assert_in_delta(-150, snapshot.offset[1], 0.5)
    assert_in_delta 210, snapshot.max_offset[1], 0.5
    assert_equal snapshot.logical_scroll_top.first, snapshot.top_item
    assert_equal snapshot.logical_scroll_bottom.first, snapshot.bottom_item
  end

  def test_pixel_bottom_and_horizontal_reveal_commands_reach_native_prepaint
    handle = GPUI::ScrollHandle.new
    handle.set_offset(x: 0, y: -41)
    assert_in_delta(-41, draw(handle).last.offset[1], 0.5)
    handle.scroll_to_bottom
    final = draw(handle).last
    assert_in_delta(-final.max_offset[1], final.offset[1], 0.5)
    assert_operator final.max_offset[1], :>, 0
    handle.scroll_to_item(8)
    side = draw(handle, axis: :horizontal).last
    assert_operator side.offset[0], :<, -250
    assert_in_delta 0, side.offset[1], 0.5
  end

  def test_nested_anchor_scrolls_on_the_next_real_frame
    handle = GPUI::ScrollHandle.new
    anchor = handle.anchor
    anchor.scroll_to
    events = draw(handle, anchor:)
    assert_in_delta(-150, events.last.offset[1], 0.5)
  end

  def test_wheel_updates_are_not_reset_by_resubmitting_a_render
    handle = GPUI::ScrollHandle.new
    handle.set_offset(x: 0, y: -12)
    events = draw(handle, wheel: [-32, -32, -32])
    assert_operator events.size, :>, 1
    assert_operator events.last.offset[1], :<, events.first.offset[1]
  end
end
