# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeDragPlatformTest < Minitest::Test
  def test_native_drag_over_and_policy
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_pointer(frames) }
    [true, false].each do |allowed|
      received = []
      decisions = []
      moves = []
      GPUI.run do |ui|
        ui.div(group: "lane", display: :row) do |row|
          row.draggable("card", style: GPUI.style(width: 98, height: 60)) { |box| box.text("Card") }
          row.drop_target(on_drop: ->(card) { received << card },
                          can_drop: ->(card) { decisions << card; allowed },
                          on_drag_move: ->(event) { moves << event },
                          group: "lane", group_drag_over: GPUI.style(border: "#225588"),
                          drag_over: GPUI.style(background: "#dadeff"),
                          style: GPUI.style(width: 120, height: 60)) { |box| box.text("Lane") }
        end
      end
      assert_includes decisions, "card"
      assert moves.any? { |event| event.inside? && event.dragged_item == "card" }
      assert_equal allowed ? ["card"] : [], received
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
