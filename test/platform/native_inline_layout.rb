# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeInlineLayoutPlatformTest < Minitest::Test
  # allium:GPUI/ScopeText
  def test_direct_wrapped_queries_without_predeclared_arrays
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_draw_windows(frames, false) }
    results = {}
    GPUI.run do |ui|
      %i[highlights default runs].each do |mode|
        callback = lambda do |metrics|
          all = metrics.line_layouts
          first = metrics.line_layout_for_index(2)
          point = metrics.position_for_index(4)
          hit = metrics.index_for_position(-1, -1)
          results[mode] = [metrics, all, first, point, hit]
        end
        ui.rich_text_layout(id: mode.to_s, mode:, style: GPUI.style(width: 75), on_layout: callback) do |r|
          r.span("éX\n" + "abcdef ghijkl " * 4)
          r.run(0...3, weight: :bold)
          r.highlight(2...7, background: "#abcdef")
          r.font_family(4...10, "Courier")
        end
      end
    end
    assert_equal 3, results.size
    results.each_value do |metrics, all, first, point, hit|
      assert_equal [0, false], hit
      assert_equal 2, point.size
      assert_equal first, all.first
      assert_equal 3, first.length
      refute_empty first.runs.first.last
      assert_predicate first.runs.first.last.first, :frozen?
      refute_empty all.last.wrap_boundaries
      assert_equal metrics.lines.last.last, all.last.wrap_boundaries.size
      assert_raises(RuntimeError) { metrics.position_for_index(0) }
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
