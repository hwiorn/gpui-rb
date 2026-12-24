# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

class NativeDragChannelTest < Minitest::Test
  Ticket = Struct.new(:name) do
    def to_json(*) = raise("must not serialize")
    def eql?(*) = raise("must compare identity")
  end

  # allium:GPUI/ScopeDrag
  def test_local_objects_are_not_copied_or_exported
    channel = GPUI::DragChannel.new
    item = Ticket.new("private title")
    calls = []
    @session = GPUI::Session.new do |ui|
      ui.draggable(item, channel: channel) {}
      ui.drop_target(channel: channel, can_drop: ->(value) { calls << value; true },
                     on_drag_move: ->(e) { calls << e.drag << e.dragged_item },
                     on_drop: ->(value) { calls << value }) {}
      ui.drop_target(channel: GPUI::DragChannel.new, can_drop: ->(_) { flunk }, on_drop: ->(_) { flunk }) {}
      ui.drop_target(on_drop: ->(_) { flunk }, on_drag_move: ->(_) { flunk }) {}
    end
    json = @session.snapshot
    refute_includes json, "private title"
    source, target, foreign, plain = JSON.parse(json).fetch("children").map { |n| n["id"] }
    assert_nil @session.drag_export(source)
    refute @session.can_drop?(source, foreign)
    @session.drag_move(source, plain, [1, 2, 3, 4])
    @session.drag_move(source, target, [1, 2, 3, 4])
    item.name = "renamed"
    current, target = JSON.parse(@session.snapshot).fetch("children").map { |n| n["id"] }
    assert_equal source, current
    @session.transfer(current, target)
    assert_equal 4, calls.size
    calls.each { |value| assert_same item, value }
    item = Ticket.new(item.name)
    new_source, new_target = JSON.parse(@session.snapshot).fetch("children").map { |n| n["id"] }
    refute_equal source, new_source
    refute @session.can_drop?(source, new_target)
    @session.close
    refute @session.can_drop?(new_source, new_target)
  end

  def test_group_and_dynamic_styles_use_the_matching_payload
    lane = GPUI::DragChannel.new
    ticket = Ticket.new("ready")
    padding = 12
    @session = GPUI::Session.new do |ui|
      ui.draggable(ticket, channel: lane) {}
      ui.drop_target(channel: lane, group: "batch", group_drag_over: GPUI.style(padding: padding, width: 130),
                     drag_over: ->(drag) { GPUI.style(background: drag.name == "ready" ? "#ddffdd" : "#fff0dd") },
                     on_drop: ->(_) {}) {}
    end
    item, target = JSON.parse(@session.snapshot)["children"]
    assert_equal 12, target.dig("group_drag_over", "padding")
    assert target.fetch("dynamic_drag_over")
    assert_equal 0xddffdd, @session.drag_highlight(item.fetch("id"), target.fetch("id"))[:background]
    padding = 18
    target = JSON.parse(@session.snapshot).fetch("children").last
    assert_equal 18, target.dig("group_drag_over", "padding")
    ticket.name = "draft"
    assert_equal 0xfff0dd, @session.drag_highlight(item.fetch("id"), target.fetch("id"))[:background]
  end

  def test_interactive_preview_and_auxiliary_control
    seen = []
    @session = GPUI::Session.new do |ui|
      visual = GPUI.drag_preview(interactive: true) do |box|
        box.interactive(on_move: ->(event) { seen << event.x }) { |face| face.text("Move") }
      end
      ui.draggable("ready", preview: visual, on_aux_click: ->(button) { seen << button }) {}
    end
    node = JSON.parse(@session.snapshot)["children"].first
    control = node.dig("preview", "live", "children", 0)
    assert_equal "interactive", control["kind"]
    @session.pointer(control.fetch("id"), "move", [6.0, 5.0, 0.0, 0.0], nil, 0)
    @session.drag_aux(true, node.fetch("id"), "middle")
    assert_equal [6.0, :middle], seen
  end

  def test_local_routing_rejects_accidental_export_or_kind_mix
    channel = GPUI::DragChannel.new
    GPUI.build do |ui|
      assert_raises(TypeError) { ui.draggable("x", channel: "bad") {} }
      assert_raises(ArgumentError) { ui.draggable("x", channel: channel, external_drag_payload: [GPUI::DragFile.new(path: "/a")]) {} }
      assert_raises(ArgumentError) { ui.drop_target(channel: channel, payload_kind: "a", on_drop: ->(_) {}) {} }
      assert_raises(ArgumentError) { ui.drop_target(drag_over: GPUI.style(hover: "#000000"), on_drop: ->(_) {}) {} }
    end
  end

  def test_runtime_type_and_expired_preview
    channel = GPUI::DragChannel.new(Integer)
    GPUI.build { |ui| assert_raises(TypeError) { ui.draggable("bad", channel: channel) {} } }
    payload = 1
    seen = []
    @session = GPUI::Session.new do |ui|
      hint = GPUI.drag_preview(interactive: true) do |visual|
        visual.interactive(on_move: ->(e) { seen << e.x }) { |face| face.text("Preview") }
      end
      ui.draggable(payload, channel: channel, preview: hint, on_aux_click: ->(b) { seen << b }) {}
    end
    source = JSON.parse(@session.snapshot).fetch("children").first
    old_id = source.fetch("id")
    move = source.dig("preview", "live", "children", 0, "id")
    payload = 2
    @session.snapshot
    assert_nil @session.drag_visual(old_id)
    @session.pointer(move, "move", [6.0, 5.0, 0.0, 0.0], nil, 0)
    @session.drag_aux(true, old_id, "middle")
    assert_empty seen
  end

  def test_example_uses_separate_local_channel
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/native_drag.rb", __dir__))
    assert app.drag(2, to: 0).text?("No release yet")
    assert app.drag(2, to: 1).text?("Review 1")
    assert app.drag(2, to: 1).text?("Review 2")
  ensure
    app&.close
  end

  def test_export_resolves_current_callback_only_at_handoff
    seen = []
    name = "first"
    allow = true
    @session = GPUI::Session.new do |ui|
      captured = name
      resolver = lambda do |payload|
        seen << [captured, payload]
        [GPUI::DragFile.new(path: "/tmp/private-file")] if allow
      end
      ui.draggable("ticket", external_drag_payload: resolver) {}
      ui.drop_target(on_drop: ->(_) {}) {}
    end
    frame = @session.snapshot
    refute_includes frame, "/tmp/private-file"
    source, target = JSON.parse(frame)["children"].map { |n| n["id"] }
    @session.transfer(source, target)
    name = "second"
    current = JSON.parse(@session.snapshot)["children"].first["id"]
    assert_equal source, current
    assert_empty seen
    assert_equal [["/tmp/private-file", false]], @session.drag_export(source)
    assert_equal [["second", "ticket"]], seen
    allow = false
    assert_nil @session.drag_export(source)
    @session.close
    assert_nil @session.drag_export(source)
    assert_equal 2, seen.size
  end

  def test_export_refuses_invalid_results_and_channel_values
    result = []
    item = GPUI::DragPayload.new(kind: "release", data: { "id" => 9 })
    @session = GPUI::Session.new do |ui|
      ui.draggable(item, external_drag_payload: ->(payload) { assert_same item, payload; result }) {}
    end
    source = JSON.parse(@session.snapshot)["children"].first["id"]
    [[], ["/tmp/raw"], false, Array.new(1025, GPUI::DragFile.new(path: "/tmp/f"))].each do |invalid|
      result = invalid
      assert_raises(ArgumentError) { @session.drag_export(source) }
    end
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.draggable(item, channel: GPUI::DragChannel.new, external_drag_payload: ->(_) { flunk }) {} }
    end
  end

  def test_standalone_auxiliary_is_not_a_drag_and_retires_disabled_callbacks
    seen = []
    disabled = false
    @session = GPUI::Session.new do |ui|
      ui.auxiliary(disabled: disabled, on_aux_click: ->(button) { seen << button },
                   on_aux_event: ->(e) { seen << e.x }) { |face| face.text("Tab") }
    end
    control = JSON.parse(@session.snapshot)["children"].first
    assert_equal "auxiliary", control["kind"]
    @session.drag_aux(false, control.fetch("id"), "middle", 5.0, 7.0, 1, 0)
    assert_equal [:middle, 5.0], seen
    disabled = true
    refute JSON.parse(@session.snapshot)["children"].first.key?("id")
    @session.drag_aux(false, control.fetch("id"), "right", 1.0, 2.0, 1, 0)
    assert_equal [:middle, 5.0], seen
    GPUI.build { |ui| assert_raises(ArgumentError) { ui.auxiliary {} } }
  end

  def teardown
    @session&.close
  end
end
