# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeShapedPlatformTest < Minitest::Test
  def test_measured_runs_and_utf8_queries
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_draw_windows(frames, false) }
    reports = {}
    GPUI.run do |ui|
      %i[default runs highlights].each do |mode|
        ui.rich_text_layout(id: mode.to_s, mode:, indices: [0, 2, 4], points: [[-1, -1]],
                            on_layout: ->(report) { reports[mode] = report }) do |line|
          line.span("éX", weight: :bold, background: "#FFEA99")
          line.span("\nABC", font: "Courier", italic: true)
        end
      end
    end
    assert_equal 3, reports.size
    reports.each_value do |report|
      assert_equal "éX\nABC", report.text
      assert_equal [3, 3], report.lines.map(&:first)
      assert_equal [0, 0, 1], report.line_indices
      assert_equal [[0, false]], report.hits
      assert_equal 3, report.positions.compact.size
      assert_operator report.bounds.last, :>, 0
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
