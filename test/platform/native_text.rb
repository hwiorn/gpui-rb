# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeTextPlatformTest < Minitest::Test
  def test_paint_and_hit_test
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_draw_windows(frames, false) }
    reports = {}
    GPUI.run do |ui|
      %i[both background foreground none].each do |pass|
        ui.text_layout("éX\nABC", id: pass.to_s, paint: pass, indices: [0, 2, 4],
                       points: [[-1, -1]], highlights: [[0, 2, "#FFEA99"]]) { |report| reports[pass] = report }
      end
      ui.text("Title", id: "heading")
      ui.text("Decoration", accessible: false)
      %i[default runs highlights].each do |mode|
        ui.rich_text(mode:) { |r| r.span("Native", background: "#FFEEDD", font: "Courier") }
      end
    end
    assert_equal 4, reports.size
    reports.each_value do |report|
      assert_equal "éX\nABC", report.text
      assert_equal "éX\nABC", report.wrapped_text
      assert_equal [0, 0, 1], report.line_indices
      assert_operator report.bounds.last, :>, 0
      assert_operator report.line_height, :>, 0
      assert_equal [3, 3], report.lines.map(&:first)
      assert_equal [[0, false]], report.hits
      assert_equal 3, report.positions.compact.length
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
