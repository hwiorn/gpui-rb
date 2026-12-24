# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

class NativePayloadTest < Minitest::Test
  # allium:GPUI/EventRouting
  def test_structured_payload_is_private_frozen_and_type_routed
    name = +"private title"
    fields = { "tags" => [name, { "flag" => true }], "count" => 2, "ratio" => 0.5, "deleted" => nil }
    payload = GPUI::DragPayload.new(kind: "ticket", data: fields)
    name.clear
    fields.clear
    assert_equal "private title", payload.data["tags"][0]
    assert_raises(FrozenError) { payload.data["tags"][1]["flag"] = false }
    assert_raises(FrozenError) { payload.data["tags"][0].clear }
    assert_raises(FrozenError) { payload.data["tags"] << false }
    got = []
    @app = GPUI::Testing::Driver.new do |ui|
      ui.draggable(payload, preview: "Move ticket") {}
      ui.draggable("plain") {}
      ui.drop_target(on_drop: ->(s) { got << s }) {}
      ui.drop_target(payload_kind: "ticket", can_drop: ->(p) { p.data["count"] == 2 },
                     on_drop: ->(p) { got << p }) {}
      ui.drop_target(payload_kind: "other", can_drop: ->(_) { flunk }, on_drop: ->(_) { flunk }) {}
    end
    refute_includes @app.snapshot, "private title"
    assert_equal "Move ticket", JSON.parse(@app.snapshot).dig("children", 0, "preview")
    @app.drag(0, to: 0).drag(1, to: 1).drag(0, to: 2)
    assert_empty got
    @app.drag(0, to: 1).drag(1, to: 0)
    assert_same payload, got.first
    assert_equal [payload, "plain"], got
  end

  def test_tokens_and_rich_click
    payload = GPUI::DragPayload.new(kind: "file", data: { "id" => 1 })
    seen = []
    @session = GPUI::Session.new do |ui|
      ui.draggable(payload, on_aux_event: ->(event) { seen << event }) {}
      ui.drop_target(payload_kind: "file", on_drop: ->(item) { seen << item },
                     on_drag_move: ->(event) { seen << event.dragged_item }) {}
      ui.drop_target(on_drop: ->(_) { flunk }, on_drag_move: ->(_) { flunk }) {}
    end
    source, target, other = JSON.parse(@session.snapshot)["children"].map { |n| n["id"] }
    @session.drag_move(source, other, [0, 0, 10, 10])
    @session.drag_move(source, target, [1, 1, 10, 10])
    assert_equal [payload], seen
    @session.drag_aux(true, source, "middle", 12.5, 21.0, 2, 5)
    event = seen.last
    assert_equal [:middle, 12.5, 21.0, 2, true, false, true, false],
                 [event.button, event.x, event.y, event.click_count, event.shift, event.alt, event.control, event.platform]
    payload = GPUI::DragPayload.new(kind: "file", data: { "id" => 1.0 })
    fresh, dest = JSON.parse(@session.snapshot)["children"].map { |n| n["id"] }
    refute_equal source, fresh
    @session.transfer(source, dest)
    assert_equal 2, seen.length
  end

  def test_no_implicit_coercion_cycles_or_oversized_previews
    cycle = []
    cycle << cycle
    [cycle, Float::INFINITY, Object.new, "a" * 65_537, [0] * 4097].each do |value|
      assert_raises(ArgumentError, TypeError) { GPUI::DragPayload.new(kind: "ticket", data: { "value" => value }) }
    end
    assert_raises(TypeError) { GPUI::DragPayload.new(kind: "ticket", data: { key: 4 }) }
    GPUI.build do |ui|
      ["", "\n", "\0", "a" * 257, "\xff".b].each do |text|
        assert_raises(ArgumentError) { ui.draggable("x", preview: text) {} }
      end
      assert_raises(ArgumentError) { ui.drop_target(payload_kind: " ", on_drop: ->(_) {}) {} }
    end
  end

  def test_custom_preview_has_no_live_controls
    preview = GPUI.drag_preview(gap: 2) do |card|
      card.text("Release")
      card.row { |row| row.text("Ticket 42") }
    end
    @app = GPUI::Testing::Driver.new { |ui| ui.draggable("a", preview: preview) {} }
    wire = JSON.parse(@app.snapshot).dig("children", 0, "preview")
    assert_equal "Ticket 42", wire.dig("children", 1, "children", 0, "content")
    assert_raises(ArgumentError) { GPUI.drag_preview { |box| box.button("Bad") {} } }
    assert_raises(ArgumentError) { GPUI.drag_preview { |box| 64.times { box.text("Row") } } }
    assert_raises(ArgumentError) { GPUI.drag_preview { |box| box.text("a" * 2050) } }
  end

  def teardown
    @app&.close
    @session&.close
  end
end
