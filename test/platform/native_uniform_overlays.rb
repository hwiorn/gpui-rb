# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

raise "expected the in-memory platform" unless defined?(GPUI::TEST_PLATFORM) && GPUI::TEST_PLATFORM

# allium:GPUI/ScopeUniform
class NativeUniformOverlaysPlatformTest < Minitest::Test
  def test_native_height_wire_accepts_auto_but_rejects_invalid_samples
    session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 3, row_height: :auto) { |row, index| row.text(index.to_s) }
    end
    json = session.snapshot
    GPUI.send(:native_validate, json)
    [0, -1, 65_536, "dynamic", false].each do |height|
      frame = JSON.parse(json)
      frame.fetch("children").first["row_height"] = height
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  ensure
    session&.close
  end

  def test_native_sample_controls_intrinsic_row_and_viewport_heights
    measures = []
    mark = GPUI::UniformListDecoration.new do |draw, view|
      measures << view
      draw.rect(0, view.row_y(view.first), 3, 7, fill: "#265fa8")
    end
    drive(:test_keys, %w[tab]) do |ui|
      ui.uniform_list(count: 2, height: :auto, width: 180, row_height: :auto, width_from_item: 1,
                      decoration: mark) do |row, index|
        row.text("Item #{index}", style: GPUI.style(height: index == 1 ? 31 : 18))
      end
    end
    refute_empty measures
    assert_in_delta 31, measures.first.row_height, 0.1
    assert_in_delta 62, measures.first.height, 0.1
    assert_equal [0, 2], [measures.first.first, measures.first.limit]
  end

  def test_native_layers_click_the_current_viewport_not_the_row_below
    events = []
    scroll = GPUI::UniformListScrollHandle.new
    scroll.scroll_to_item(25, strategy: :top, strict: true)
    line = GPUI::UniformListDecoration.new do |pen, view|
      pen.rect(0, view.row_y(view.logical_scroll_top_index), 4, 5, fill: "#265fa8")
    end
    pin = GPUI::UniformListDecoration.interactive do |ui, view|
      ui.button("Pin top", style: GPUI.style(width: 150, height: 44)) do
        events << [:pin, view.logical_scroll_top_index]
      end
    end
    drive(:test_click_keys, 30, 30, []) do |ui|
      ui.uniform_list(count: 1_000, height: 120, width: 240, row_height: 44, y_flipped: true,
                      track_scroll: scroll, decoration: [line, pin]) do |row, index|
        row.button("Record #{index}", style: GPUI.style(width: 150, height: 44)) { events << [:row, index] }
      end
    end
    assert_equal [[:pin, 25]], events
  end

  def test_native_wheel_keeps_the_partially_visible_flipped_row_as_the_logical_top
    views = []
    label = GPUI::UniformListDecoration.interactive do |ui, view|
      views << view
      ui.text("Top #{view.logical_scroll_top_index}")
    end
    drive(:test_wheel, 85, 55, [-7, -7]) do |ui|
      ui.uniform_list(count: 100, height: 80, width: 240, row_height: 20, scroll_to: 50,
                      y_flipped: true, decoration: label) do |row, index|
        row.text("Record #{index}")
      end
    end
    assert_equal 50, views.first.logical_scroll_top_index
    partial = views.find { |view| view.row_y(view.logical_scroll_top_index).negative? }
    refute_nil partial
    assert_equal partial.limit - 1, partial.logical_scroll_top_index
    assert_operator partial.row_y(partial.logical_scroll_top_index), :>, -partial.row_height
  end

  private

  def drive(action, *arguments, &render)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| send(action, frames, *arguments) }
    GPUI.run(size: [360, 240], &render)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
