# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class DocumentWindowTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/CloseRequest
  def test_close_request_is_routed_and_its_answer_returned
    asked = []
    @app = GPUI::Windows.new
    [false, true].each_with_index do |answer, index|
      ask = lambda do
        asked << index
        GPUI.desktop.title = "asked"
        answer
      end
      @app.window(on_close_request: ask) { |ui| ui.text(asked.length.to_s) }
    end
    assert JSON.parse(@app.frames.first).dig("window", "observe_close")
    @app.open(4, 0)
    @app.open(9, 1)
    assert_equal false, @app.close_request(4)
    assert_equal [0], asked
    assert_equal "1", JSON.parse(@app.poll.to_h.fetch(4)).dig("patch", 0, 1, "content")
    assert_equal "asked", JSON.parse(@app.effects.to_h.fetch(4)).fetch("text")
    # An accepted close is queued like desktop.close, so the platform waits.
    assert_equal false, @app.close_request(9)
    assert_equal %w[title close], @app.effects.map { |_, json| JSON.parse(json).fetch("kind") }
    assert_equal true, @app.close_request(9)
    assert_equal [0, 1], asked
    assert_equal true, @app.close_request(77)
  end

  # allium:GPUI/CloseCommand
  def test_close_command_is_not_asked_again
    @app = GPUI::Windows.new
    @app.window(on_open: -> { GPUI.desktop.close }, on_close_request: -> { flunk "asked" }) { |ui| ui.text("x") }
    @app.open(1, 0)
    assert_equal false, @app.close_request(1)
    @app.effects
    assert_equal true, @app.close_request(1)
  end

  # allium:GPUI/CloseRequest
  def test_accepted_close_keeps_the_work_of_its_callback
    saved = GPUI.state("no")
    @app = GPUI::Windows.new
    accept = lambda do
      saved.value = "yes"
      GPUI.desktop.add_recent_document("/mock/a.txt")
      @app.window { |ui| ui.text("child") }
      true
    end
    @app.window(on_close_request: accept) { |ui| ui.text("editor") }
    @app.window { |ui| ui.text(saved.value) }
    @app.frames
    @app.open(1, 0)
    @app.open(2, 1)
    assert_equal false, @app.close_request(1)
    assert_predicate @app, :busy?
    assert_equal 1, @app.take_openings.length
    assert_equal "yes", JSON.parse(@app.poll.to_h.fetch(2)).dig("patch", 0, 1, "content")
    assert_equal [[1, "add_recent_document"], [1, "close"]], @app.effects.map { |id, json| [id, JSON.parse(json).fetch("kind")] }
  end

  # allium:GPUI/CloseRequest
  def test_close_request_needs_a_boolean_answer
    [nil, 1, "no"].each do |bad|
      driver = GPUI::Testing::Driver.new(on_close_request: -> { bad }) { |ui| ui.text("x") }
      assert_raises(TypeError) { driver.request_close }
      assert_predicate driver, :closed?
    end
  end

  # allium:GPUI/CloseRequest
  def test_driver_keeps_or_closes_the_window
    dirty = GPUI.state(true)
    ask = lambda do
      GPUI.desktop.prompt("Discard?", buttons: %w[Keep Discard]) { |i| GPUI.desktop.close if i == 1 } if dirty.value
      !dirty.value
    end
    @driver = GPUI::Testing::Driver.new(on_close_request: ask) do |ui|
      ui.button("Save") { dirty.value = false }
    end
    assert_equal false, @driver.request_close
    assert_equal [:prompt], @driver.pending_requests
    @driver.reply(:prompt, 0)
    @driver.press("Save")
    assert_equal true, @driver.request_close
    assert_predicate @driver, :closed?
    assert_raises(IOError) { @driver.request_close }

    plain = GPUI::Testing::Driver.new { |ui| ui.text("x") }
    assert_equal true, plain.request_close
    assert_predicate plain, :closed?
  end

  # allium:GPUI/WindowActivation
  def test_activation_is_routed_and_deduplicated
    seen = []
    @app = GPUI::Windows.new
    2.times { |i| @app.window(on_activate: ->(active) { seen << [i, active] }) { |ui| ui.text(seen.length.to_s) } }
    assert JSON.parse(@app.frames.first).dig("window", "observe_activation")
    @app.open(1, 0)
    @app.open(2, 1)
    assert @app.activation(1, true)
    refute @app.activation(1, true)
    assert @app.activation(1, false)
    assert @app.activation(2, true)
    @app.close(2)
    refute @app.activation(2, false)
    assert_equal [[0, true], [0, false], [1, true]], seen
  end

  # allium:GPUI/WindowActivation
  def test_driver_activation_rebuilds
    active = GPUI.state("unknown")
    @driver = GPUI::Testing::Driver.new(on_activate: ->(on) { active.value = on.to_s }) { |ui| ui.text(active.value) }
    assert @driver.activate(false).text?("unknown")
    assert @driver.activate(true).text?("true")
    assert @driver.activate(false).text?("false")
    assert_raises(TypeError) { @driver.activate(nil) }
  end

  def test_options_are_opt_in_and_typed
    window = JSON.parse(GPUI::Session.new {}.snapshot).fetch("window")
    refute window.key?("observe_close")
    refute window.key?("observe_activation")
    assert_raises(TypeError) { GPUI::Session.new(on_close_request: true) {} }
    assert_raises(TypeError) { GPUI::Session.new(on_activate: :yes) {} }
  end

  # allium:GPUI/DocumentState
  # allium:GPUI/DocumentServices
  def test_commands_are_queued_with_absolute_paths
    commands = lambda do
      desk = GPUI.desktop
      desk.edited = true
      desk.document_path = "notes.txt"
      desk.document_path = nil
      desk.open_path("notes.txt")
      desk.add_recent_document("notes.txt")
      desk.request_attention
      desk.bell
      assert_raises(TypeError) { desk.edited = nil }
      ["", "a\0b"].each do |bad|
        assert_raises(ArgumentError) { desk.document_path = bad }
        assert_raises(ArgumentError) { desk.open_path(bad) }
        assert_raises(ArgumentError) { desk.add_recent_document(bad) }
      end
      assert_raises(TypeError) { desk.open_path(nil) }
    end
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    path = File.expand_path("notes.txt")
    assert_equal [
      {"kind" => "edited", "value" => true},
      {"kind" => "document_path", "path" => path},
      {"kind" => "document_path", "path" => nil},
      {"kind" => "open_path", "path" => path},
      {"kind" => "add_recent_document", "path" => path},
      {"kind" => "request_attention"},
      {"kind" => "bell"}
    ], @app.effects.map { |_, json| JSON.parse(json) }
  end
end
