# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

raise "expected the in-memory platform" unless defined?(GPUI::TEST_PLATFORM) && GPUI::TEST_PLATFORM

class NativeDecorPlatformTest < Minitest::Test
  def test_first_draw_includes_the_actual_scroll_target_and_painted_quad
    plain = scene(nil, scroll_to: 60)
    snapshots = []
    mark = GPUI::UniformListDecoration.new do |draw, viewport|
      snapshots << viewport
      draw.rect(0, viewport.row_y(viewport.logical_scroll_top_index), 48, 8, fill: "#265fa8")
    end
    decorated = scene(mark, scroll_to: 60)
    assert_equal 60, snapshots.first.logical_scroll_top_index
    assert_equal [60, 64], [snapshots.first.first, snapshots.first.limit]
    assert_operator decorated.fetch("quads"), :>, plain.fetch("quads")
  end

  def test_first_draw_of_a_flipped_list_has_a_passive_layout_and_no_extra_render
    observed = []
    badge = GPUI::UniformListDecoration.overlay do |ui, view|
      observed << view.logical_scroll_top_index
      ui.row(style: GPUI.style(background: "#265fa8")) do |line|
        line.text("First visible record #{view.logical_scroll_top_index}",
                  style: GPUI.style(background: "#DBE9FF", width: 96, height: 16))
      end
    end
    plain = scene(nil, scroll_to: 25, y_flipped: true)
    decorated = scene(badge, scroll_to: 25, y_flipped: true)
    assert_equal 25, observed.first
    # Both the row and its text child must paint; the in-memory platform can elide glyph sprites.
    assert_equal 2, decorated.fetch("quads") - plain.fetch("quads")
  end

  def test_wheel_recomputes_decorations_for_the_current_visible_rows
    tops = []
    mark = GPUI::UniformListDecoration.new do |draw, view|
      tops << view.first
      draw.line(0, view.row_y(view.first), view.width, view.row_y(view.first), color: "#265fa8")
    end
    with_list(mark) { |frames| GPUI.send(:test_wheel, frames, 82, 56, [-48] * 6) }
    assert_equal 0, tops.first
    assert_operator tops.max, :>, 0
  end

  def test_a_failed_prepaint_preserves_the_original_exception
    original = ArgumentError.new("invalid decoration")
    mark = GPUI::UniformListDecoration.new { raise original }
    assert_same original, assert_raises(ArgumentError) { scene(mark) }
  end

  private

  def scene(decoration, **options)
    with_list(decoration, **options) do |frames|
      JSON.parse(GPUI.send(:test_draw_windows, frames, false)).fetch(0)
    end
  end

  def with_list(decoration, **options)
    raise "an app is already active" if GPUI.instance_variable_get(:@windows)

    app = GPUI::Windows.new
    GPUI.instance_variable_set(:@windows, app)
    begin
      app.window(size: [360, 240]) do |ui|
        ui.uniform_list(count: 100, width: 240, height: 80, row_height: 20, decoration:, **options) do |row, i|
          row.text("Row #{i}")
        end
      end
      yield app.frames
    rescue RuntimeError => error
      raise GPUI.instance_variable_get(:@callback_error) || error
    ensure
      app.shutdown
      GPUI.instance_variable_set(:@callback_error, nil)
      GPUI.instance_variable_set(:@windows, nil)
    end
  end
end
