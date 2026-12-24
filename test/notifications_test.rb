# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

class NotificationsTest < Minitest::Test
  # allium:GPUI/Notifications
  def test_explicit_identity_is_required_and_shared
    assert_raises(ArgumentError) { GPUI::Session.new(app_id: "bad id") {} }
    assert_raises(ArgumentError) { GPUI::Session.new(app_name: "Notes") {} }
    assert_raises(TypeError) { GPUI::Session.new(app_id: 8) {} }
    one = GPUI::Session.new(on_open: -> { GPUI.desktop.system_notification("new", tag: "n") }) {}
    one.snapshot
    assert_raises(ArgumentError) { one.start }
    assert_empty one.drain_effects
    windows = GPUI::Windows.new
    windows.window(app_id: "org.example.a") {}
    windows.window(app_id: "org.example.b") {}
    assert_raises(ArgumentError) { windows.frames }
  ensure
    one&.close
  end

  def test_replace_response_and_dismissal
    app = GPUI::Windows.new(app_id: "org.example.demo", app_name: "Notes")
    events = []
    action = lambda do
      ui = GPUI.desktop
      ui.system_notification("Before", tag: "work") { flunk "replaced" }
      ui.system_notification("After", tag: "work", body: "Done", actions: {"open" => "Open", "archive" => "Archive"}) do |id|
        events << id
        GPUI.desktop.copy("updated")
      end
      ui.system_notification("Other", tag: "other") { flunk "dismissed" }
      ui.dismiss_notification("other")
    end
    app.window(on_open: action) { |ui| ui.text("Done") }
    identity = JSON.parse(app.frames.first).dig("window","identity")
    assert_equal({"identifier"=>"org.example.demo", "name"=>"Notes"}, identity)
    app.open(9,0)
    app.poll
    commands = app.effects.map { |_,record| JSON.parse(record) }
    assert_equal %w[notification dismiss_notification notification notification dismiss_notification], commands.map { |c| c["kind"] }
    assert_equal [["open", "Open"], ["archive", "Archive"]], commands[2]["actions"]
    tag = commands[2].fetch("tag")
    app.notification_response(9,commands.last.fetch("tag"),nil)
    app.notification_response(9,tag,"open")
    app.notification_response(9,tag,"open")
    assert_equal ["open"], events
    assert_equal "updated",JSON.parse(app.effects.first.last)["text"]
    assert app.busy?
    app.close(9)
    app.notification_response(9,tag,"open")
    assert_equal ["open"], events
  ensure
    app&.shutdown
  end

  def test_reject_invalid_values_before_posting
    session = GPUI::Session.new(app_id: "org.example.notes", on_open: lambda {
      desk = GPUI.desktop
      assert_raises(ArgumentError) { desk.system_notification("ok",tag: "") }
      assert_raises(TypeError) { desk.system_notification("ok",tag: "a", actions: []) }
      assert_raises(TypeError) { desk.system_notification("ok",tag: "a", actions: {a: "A"}) }
      assert_raises(ArgumentError) { desk.system_notification("ok",tag: "a", actions: {"" => "A"}) }
    }) {}
    session.snapshot
    session.start
    assert_empty session.drain_effects
  ensure
    session&.close
  end
end
