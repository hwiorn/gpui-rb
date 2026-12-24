# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativePayloadPlatformTest < Minitest::Test
  def test_native_structured_drag_and_preview
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_pointer(frames) }
    card = GPUI::DragPayload.new(kind: "ticket", data: { "id" => 7 })
    moves = []
    dropped = []
    GPUI.run do |ui|
      ui.row do |row|
        row.draggable(card, preview: "Move ticket 7", style: GPUI.style(width: 98, height: 60)) { |box| box.text("Ticket") }
        row.drop_target(payload_kind: "ticket", can_drop: ->(value) { value.data["id"] == 7 },
                        on_drag_move: ->(e) { moves << e.drag },
                        on_drop: ->(item) { dropped << item },
                        style: GPUI.style(width: 120, height: 60)) { |box| box.text("Lane") }
      end
    end
    assert_includes moves, card
    assert_equal [card], dropped
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
