# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

class DesktopTest < Minitest::Test
  def setup
    @app = GPUI::Windows.new
  end

  def teardown
    @app.shutdown
  end

  def start(&callback)
    @app.window(on_open: callback) { |ui| ui.text("main") }
    @app.frames
    @app.open(42, 0)
    @app.poll
  end

  def commands
    @app.effects.map { |route, command| [route, JSON.parse(command, symbolize_names: true)] }
  end

  # allium:GPUI/DesktopActions
  def test_deferred_clipboard_and_nested_callbacks
    seen = []
    title = +"Custom"
    start do
      GPUI.desktop.title = title
      GPUI.desktop.copy("ruby")
      GPUI.desktop.paste { |text| seen << text; GPUI.desktop.copy(text.upcase) if text }
    end
    title.clear
    first = commands
    assert_equal [42,42,42], first.map(&:first)
    assert_equal %w[title copy paste], first.map { |_,cmd| cmd[:kind] }
    assert_equal "Custom", first.first.last.fetch(:text)
    assert_empty seen
    ticket = first.last.last.fetch(:ticket)
    @app.reply(42, ticket, '"new"', nil)
    @app.reply(42, ticket, '"duplicate"', nil)
    assert_equal ["new"], seen
    assert_equal [[42,{kind:"copy", text:"NEW"}]], commands
    assert @app.busy?
    @app.poll
    refute @app.busy?
  end

  def test_dialog_cancellation_close_and_errors
    seen = []
    start do
      GPUI.desktop.choose_paths(multiple: true) { |paths| seen << paths }
      GPUI.desktop.paste { |text| seen << text }
    end
    pick, paste = commands.map { |_,cmd| cmd[:ticket] }
    @app.reply(42, pick, "null", nil)
    assert_equal [nil], seen
    @app.close(42)
    @app.reply(42, paste, '"late"', nil)
    assert_equal [nil], seen
    assert_empty commands
  end

  def test_window_routes_and_original_errors
    @app.window(on_open: -> { GPUI.desktop.paste { flunk "wrong route" } }) { |ui| ui.text("1") }
    @app.window(on_open: -> { GPUI.desktop.paste { |text| raise ArgumentError, text } }) { |ui| ui.text("2") }
    @app.frames
    @app.open(1,0)
    @app.open(2,1)
    ticket = commands.to_h.fetch(2).fetch(:ticket)
    err = assert_raises(ArgumentError) { @app.reply(2,ticket,'"preserved"',nil) }
    assert_equal "preserved", err.message
    @app.reply(2,ticket,'"ignored"',nil)
  end

  def test_dialog_arguments_and_result_types
    got = []
    start do
      GPUI.desktop.choose_paths(files: false, directories: true, prompt: "Pick") { |v| got << v }
      GPUI.desktop.save_path(directory: ".", name: "a b.txt") { |v| got << v }
      GPUI.desktop.prompt("Question", level: :warning, buttons: %w[Yes No]) { |v| got << v }
    end
    pick, save, prompt = commands.map(&:last)
    assert_equal ["choose_paths",false,true,false,"Pick"], pick.values_at(:kind,:files,:directories,:multiple,:prompt)
    assert_equal ["save_path", File.expand_path("."), "a b.txt"],save.values_at(:kind,:directory,:name)
    assert_equal ["prompt", "warning", %w[Yes No]], prompt.values_at(:kind,:level,:buttons)
    @app.reply(42,pick[:ticket],'["/one"]',nil)
    @app.reply(42,save[:ticket],'"/two"',nil)
    @app.reply(42,prompt[:ticket],"1",nil)
    assert_equal [["/one"],"/two",1], got
    assert got.first.frozen?
  end

  def test_transport_failure_is_not_a_cancelled_picker
    start { GPUI.desktop.choose_paths { flunk "must not dispatch" } }
    id = commands.first.last.fetch(:ticket)
    err = assert_raises(IOError) { @app.reply(42,id,"null","no picker") }
    assert_equal "no picker",err.message
  end

  def test_unsafe_arguments_never_queue_effects
    assert_raises(RuntimeError) { GPUI.desktop }
    client = nil
    start do
      client = GPUI.desktop
      assert_raises(ArgumentError) { client.choose_paths(files: false) {} }
      assert_raises(TypeError) { client.choose_paths(multiple: "yes") {} }
      assert_raises(ArgumentError) { client.save_path(directory: ".", name: "../file") {} }
      assert_raises(ArgumentError) { client.prompt("hi", buttons: []) }
      assert_raises(ArgumentError) { client.open_url("file:///tmp/file") }
      assert_raises(ArgumentError) { client.open_url("https://x\ncopy") }
      assert_raises(ArgumentError) { client.copy("a\0b") }
      assert_raises(ArgumentError) { client.paste }
      assert_raises(ArgumentError) { client.notify("", duration: 1) }
    end
    assert_raises(RuntimeError) { client.copy("stale") }
    assert_empty commands
  end

  def test_management_operations_are_ordered
    start do
      client = GPUI.desktop
      client.activate
      client.maximize
      client.toggle_fullscreen
      client.minimize
      client.reveal(".")
      client.open_url("https://example.com/")
      client.close
    end
    assert_equal %w[activate maximize toggle_fullscreen minimize reveal open_url close], commands.map { |_,c| c[:kind] }
  end

  # allium:GPUI/Notifications
  def test_notice_replaces_prior_notice_and_is_not_an_os_request
    start do
      GPUI.desktop.notify("A")
      GPUI.desktop.notify("B",duration: 0.1,level: :warning)
    end
    session = @app.fetch(42)
    assert_equal({"text"=>"B","level"=>"warning"}, JSON.parse(session.snapshot).fetch("notice"))
    assert_empty commands
    assert @app.busy?
    session.close
    refute session.busy?
  end
end
