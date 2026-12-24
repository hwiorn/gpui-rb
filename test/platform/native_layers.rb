# frozen_string_literal: true
require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeLayersPlatformTest < Minitest::Test
  # allium:GPUI/MotionLayout
  def test_native_child_order_bounds_and_paint
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, []) }
    events = []
    GPUI.run do |ui|
      ui.div(display: :row, image_cache: :local, prepaint_order: ->(_) { [1, 0] },
             on_children_prepainted: ->(bounds) { events << [:bounds, bounds.map(&:width)] }) do |row|
        [32, 48].each do |width|
          row.measured_canvas(style: GPUI.style(width:, height: 32),
                              prepaint: ->(box) { events << [:prepare, box.width]; width }) do |pen, box, value|
            events << [:paint, value]
            pen.rect(0, 0, box.width, box.height, fill: "#265fa8")
          end
        end
      end
    end
    assert_equal [[:prepare, 48.0], [:prepare, 32.0], [:bounds, [32.0, 48.0]], [:paint, 32], [:paint, 48]], events.first(5)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
