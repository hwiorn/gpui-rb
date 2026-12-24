# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class EventLifetimeTest < Minitest::Test
  def teardown
    @session&.close
  end

  # allium:GPUI/PointerEvents
  def test_stale_identically_positioned_surfaces_ignore_late_input
    seen = []
    name = GPUI.state("A")
    @session = GPUI::Session.new do |ui|
      captured = name.value
      next if captured.empty?
      ui.interactive(on_press: ->(_) { seen << captured }) { |b| b.text("same") }
    end
    old = JSON.parse(@session.snapshot).dig("children", 0, "id")
    @session.start
    name.value = "B"
    update = JSON.parse(@session.poll)
    @session.pointer(old, "press", [0.0] * 4, "left", 0)
    assert_empty seen
    current = update.fetch("patch").first.last.fetch("id")
    refute_equal old, current
    @session.pointer(current, "press", [0.0] * 4, "left", 0)
    name.value = ""
    @session.poll
    assert_nil @session.pointer(current, "press", [0.0] * 4, "left", 0)
    assert_equal ["B"], seen
  end

  # allium:GPUI/VirtualSelection
  def test_empty_pointer_update_does_not_detach_visible_row_readers
    label = GPUI.state("before")
    click = ->(_) {}
    @session = GPUI::Session.new do |ui|
      ui.virtual_table(GPUI::TableModel.new(["v"], count: 1) { [label.value] })
      ui.interactive(on_press: click) { |b| b.text("ok") }
    end
    @session.snapshot
    @session.start
    assert_equal [["before"]], @session.rows(0, 0, 1)
    @session.pointer(0, "press", [0.0] * 4, "left", 0)
    label.value = "after"
    assert @session.busy?
    assert_equal [], JSON.parse(@session.poll).fetch("patch")
    refute @session.busy?
    assert_equal [["after"]], @session.rows(0, 0, 1)
  end

  # allium:GPUI/DropFiles
  def test_late_drops_are_not_routed_to_replacements
    seen = []
    label = GPUI.state("A")
    @session = GPUI::Session.new do |ui|
      captured = label.value
      ui.file_drop(on_drop: ->(_) { seen << captured }) { |b| b.text("Files") }
      ui.draggable("data") { |b| b.text("Item") }
      ui.drop_target(on_drop: ->(_) { seen << captured }) { |b| b.text("Target") }
    end
    files, source, target = JSON.parse(@session.snapshot).fetch("children")
    @session.start
    label.value = "B"
    @session.poll
    @session.drop_files(files.fetch("id"), ["/mock"])
    @session.transfer(source.fetch("id"), target.fetch("id"))
    assert_empty seen
  end

  def test_pointer_changes_to_lazy_row_request_a_redraw_even_without_a_structural_patch
    label = GPUI.state("before")
    click = ->(_) { label.value = "after" }
    table = GPUI::TableModel.new(["v"], count: 1) { [label.value] }
    @session = GPUI::Session.new do |ui|
      ui.virtual_table(table)
      ui.interactive(on_press: click) { |b| b.text("ok") }
    end
    @session.snapshot
    @session.start
    @session.rows(0, 0, 1)
    refute_nil @session.pointer(0, "press", [0.0] * 4, "left", 0)
    assert_equal [["after"]], @session.rows(0, 0, 1)
  end

  # allium:GPUI/DesktopActions
  def test_close_cancels_even_already_due_tasks_for_only_its_owner
    app = GPUI::Windows.new
    app.window(on_open: lambda {
      GPUI.tasks.after(0) { GPUI.desktop.close }
      GPUI.tasks.after(0) { GPUI.desktop.copy("too late") }
    }) { |ui| ui.text("one") }
    app.window(on_open: -> { GPUI.tasks.after(0) { GPUI.desktop.copy("peer") } }) { |ui| ui.text("two") }
    app.frames
    app.open(12, 0)
    app.open(17, 1)
    app.poll
    assert_equal [[12, "close", nil], [17, "copy", "peer"]], app.effects.map { |route, json|
      [route, *JSON.parse(json).values_at("kind", "text")]
    }
    refute app.busy?
  ensure
    app&.shutdown
  end

  # allium:GPUI/Notifications
  def test_replacement_does_not_let_a_delayed_response_consume_the_new_callback
    seen = []
    @session = GPUI::Session.new(app_id: "org.example.notes", on_open: lambda {
      %w[old new].each do |version|
        GPUI.desktop.system_notification(version, tag: "file:new", actions: { "ok" => "OK" }) do |action|
          seen << [version, action]
        end
      end
    }) {}
    @session.snapshot
    @session.start
    records = @session.drain_effects.map { |json| JSON.parse(json) }
    old, fresh = records.select { |record| record["kind"] == "notification" }
    @session.notification_response(old.fetch("tag"), "ok")
    @session.notification_response(fresh.fetch("tag"), "invalid")
    assert_empty seen
    @session.notification_response(fresh.fetch("tag"), "ok")
    assert_equal [["new", "ok"]], seen
    assert_equal old.fetch("tag"), records.find { |record| record["kind"] == "dismiss_notification" }.fetch("tag")
  end
end
