# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeDragTest < Minitest::Test
  # allium:GPUI/EventRouting
  def test_policy_and_live_move
    allow = false
    events = []
    move = ->(event) { events << event }
    drop = ->(payload) { events << payload }
    permit = ->(payload) { allow && payload == "card" }
    @session = GPUI::Session.new do |ui|
      ui.draggable("card") { |item| item.text("Card") }
      ui.drop_target(on_drop: drop, can_drop: permit, on_drag_move: move,
                     drag_over: GPUI.style(background: "#112233"), group: "lane",
                     group_drag_over: GPUI.style(border: "#345678")) { |item| item.text("Lane") }
    end
    source, target = JSON.parse(@session.snapshot).fetch("children")
    assert_equal 0x112233, target.dig("drag_over", "background")
    assert_equal 0x345678, target.dig("group_drag_over", "border")
    ids = [source.fetch("id"), target.fetch("id")]
    refute @session.can_drop?(*ids)
    @session.transfer(*ids)
    assert_empty events
    @session.drag_move(*ids, [-3.0, 4.5, 90.0, 20.0])
    event = events.pop
    assert_equal "card", event.drag
    assert_equal "card", event.dragged_item
    refute event.inside?
    assert_equal(-3.0, event.x)
    assert_equal 4.5, event.y
    allow = true
    assert @session.can_drop?(*ids)
    @session.transfer(*ids)
    assert_equal ["card"], events
  end

  # allium:GPUI/EventRouting
  def test_native_file_payload_auxiliary_button_and_exit
    paths = [GPUI::DragFile.new(path: "/tmp/demo.txt"), GPUI::DragFile.new(path: "/tmp/data", directory: true)]
    hits = []
    @session = GPUI::Session.new do |ui|
      ui.draggable("card", external_drag_payload: paths, on_aux_click: ->(b) { hits << b }) {}
      ui.file_drop(on_drop: ->(files) { hits << files }, on_file_drop_exit: -> { hits << :exit }) {}
    end
    json = @session.snapshot
    refute_includes json, "/tmp"
    source, files = JSON.parse(json).fetch("children")
    id = source.fetch("id")
    assert_equal [["/tmp/demo.txt", false], ["/tmp/data", true]], @session.drag_export(id)
    @session.file_drop_exit(files.fetch("id"))
    @session.drag_aux(true, id, "middle")
    assert_equal [:exit, :middle], hits
    paths.pop
    @session.snapshot
    assert_nil @session.drag_export(id)
    @session.drag_aux(true, id, "right")
    @session.file_drop_exit(files.fetch("id"))
    assert_equal [:exit, :middle], hits
  end

  def test_replaced_target_expires_and_invalid_events_are_rejected
    hits = []
    policy = ->(_) { "not boolean" }
    @session = GPUI::Session.new do |ui|
      ui.draggable("a") {}
      ui.drop_target(on_drop: ->(text) { hits << text }, can_drop: policy,
                     on_drag_move: ->(event) { hits << event }, on_aux_click: ->(button) { hits << button }) {}
    end
    source, target = JSON.parse(@session.snapshot).fetch("children")
    ids = [source.fetch("id"), target.fetch("id")]
    assert_raises(TypeError) { @session.transfer(*ids) }
    assert_raises(ArgumentError) { @session.drag_move(*ids, [0, 0, -1, 10]) }
    assert_raises(ArgumentError) { @session.drag_move(*ids, [Float::NAN, 0, 10, 10]) }
    policy = ->(_) { true }
    current = JSON.parse(@session.snapshot).fetch("children").last.fetch("id")
    refute @session.can_drop?(*ids)
    @session.drag_move(*ids, [0, 0, 10, 10])
    @session.drag_aux(false, ids.last, "right")
    assert_empty hits
    @session.drag_aux(false, current, "back")
    assert_equal [:back], hits
  end

  def test_invalid_options
    assert_raises(ArgumentError) { GPUI::DragFile.new(path: "relative") }
    assert_raises(ArgumentError) { GPUI::DragFile.new(path: "/a\0") }
    assert_raises(TypeError) { GPUI::DragFile.new(path: "/a", directory: 1) }
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.draggable("x", external_drag_payload: []) {} }
      assert_raises(TypeError) { ui.drop_target(on_drop: ->(_) {}, can_drop: 1) {} }
      assert_raises(ArgumentError) { ui.drop_target(on_drop: ->(_) {}, group_drag_over: GPUI.style(color: "#000000")) {} }
      assert_raises(ArgumentError) { ui.drop_target(on_drop: ->(_) {}, drag_over: GPUI.style(hover: "#000000")) {} }
    end
  end

  def test_example_accepts_only_ready_items
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/native_drag.rb", __dir__))
    assert app.drag(1, to: 0).text?("No release yet")
    assert app.drag(0, to: 0).text?("Released: Ready")
    assert app.press("Allow drafts").drag(1, to: 0).text?("Released: Draft")
  ensure
    app&.close
  end

  def teardown
    @session&.close
  end
end
