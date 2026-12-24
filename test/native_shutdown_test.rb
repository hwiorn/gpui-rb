# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class NativeShutdownTest < Minitest::Test
  def setup
    @calls = []
    @frames = 0
    item = GPUI::DragPayload.new(kind: "job", data: { "title" => "Move me" })
    @window = GPUI::Session.new(on_resize: ->(_w, _h) { GPUI.desktop.close }) do |ui|
      @frames += 1
      ui.draggable(item, on_aux_click: ->(_) { @calls << :aux }) {}
      ui.drop_target(payload_kind: "job", on_drop: ->(_) { @calls << :drop },
                     on_drag_move: ->(_) { @calls << :move }) {}
      ui.text_layout("Title", id: "label") { @calls << :report }
      ui.event_scope(key: :item, capture: [:press], on_event: ->(_) { @calls << :press }) {}
      control = GPUI::Accessibility.node(:slider, actions: { set_value: ->(_) { @calls << :accessible } })
      ui.accessible(control) { |child| child.text("Level") }
    end
    source, target, @text, scope, access = JSON.parse(@window.snapshot).fetch("children")
    @tokens = [source.fetch("id"), target.fetch("id")]
    @scope = scope.fetch("id")
    @action = access.fetch("a11y").fetch("actions").fetch("set_value")
    @window.start
  end

  def teardown
    @window.close
  end

  def test_shutdown_retires_both_ends_of_a_drag
    assert @window.can_drop?(*@tokens)
    @window.close
    refute @window.can_drop?(*@tokens)
    assert_equal({ "patch" => [] }, JSON.parse(@window.transfer(*@tokens)))
    assert_equal({ "patch" => [] }, JSON.parse(@window.drag_move(*@tokens, [1, 1, 50, 30])))
    assert_equal({ "patch" => [] }, JSON.parse(@window.drag_aux(true, @tokens.first, "middle")))
    assert_empty @calls
    assert_equal 1, @frames
  end

  def test_close_request_stops_delivery_before_final_native_teardown
    @window.resize(220, 180)
    refute @window.can_drop?(*@tokens)
    assert_nil @window.report_text(@text.fetch("id"), @text.fetch("request"), "expired")
    assert_equal 0, @window.route_event(@scope, "capture", "press", "expired")
    assert_nil @window.accessibility_action(@action, "expired")
    assert_empty @calls
  end

  def test_late_layout_reports_are_discarded_before_parsing
    @window.close
    assert_nil @window.report_text(@text.fetch("id"), @text.fetch("request"), "expired")
    assert_empty @calls
    assert_equal 1, @frames
  end

  def test_captured_and_accessibility_events_cannot_resurrect_closed_windows
    @window.close
    assert_equal 0, @window.route_event(@scope, "capture", "press", "expired")
    assert_nil @window.accessibility_action(@action, "expired")
    assert_empty @calls
    assert_equal 1, @frames
  end
end
