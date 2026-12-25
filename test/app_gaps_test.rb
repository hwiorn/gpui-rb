# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class AppGapsTest < Minitest::Test
  def teardown = @app&.shutdown

  # allium:GPUI/QuitRequest
  def test_quit_asks_windows_until_one_refuses
    asked = []
    answers = { first: true, second: false, third: true }
    @app = GPUI::Windows.new
    answers.each_key { |name| @app.window(on_close_request: -> { asked << name; answers[name] }) { |ui| ui.text(name.to_s) } }
    @app.window { |ui| ui.text("silent") }
    4.times { |index| @app.open(index + 1, index) }
    refute @app.quit_request
    assert_equal %i[first second], asked
    assert_empty @app.effects, "an accepting window must not close when another refuses"
    answers[:second] = true
    assert @app.quit_request
    assert_equal %i[first second first second third], asked
    assert_empty @app.effects
  end

  # allium:GPUI/QuitRequest
  def test_a_refusing_window_can_still_act
    @app = GPUI::Windows.new
    refuse = lambda do
      GPUI.desktop.title = "Unsaved"
      false
    end
    @app.window(on_close_request: refuse) { |ui| ui.text("x") }
    @app.open(1, 0)
    refute @app.quit_request
    assert @app.busy?
    assert_equal ["title"], @app.effects.map { |_, json| JSON.parse(json)["kind"] }
  end

  # allium:GPUI/QuitRequest
  def test_quit_needs_a_boolean_answer_and_skips_decided_windows
    @app = GPUI::Windows.new
    @app.window(on_close_request: -> { :later }) { |ui| ui.text("x") }
    @app.window(on_open: -> { GPUI.desktop.close }, on_close_request: -> { flunk "asked" }) { |ui| ui.text("y") }
    @app.open(2, 1)
    assert @app.quit_request
    @app.open(1, 0)
    assert_raises(TypeError) { @app.quit_request }
  end

  # allium:GPUI/ObliqueSpan
  def test_spans_and_highlights_can_be_oblique
    session = GPUI::Session.new do |ui|
      ui.rich_text { |line| line.span("a", italic: :oblique); line.span("b", italic: true); line.span("c") }
    end
    slants = []
    visit = lambda do |node|
      case node
      when Hash
        slants << node["italic"] if node.key?("italic")
        node.each_value(&visit)
      when Array then node.each(&visit)
      end
    end
    visit.call(JSON.parse(session.snapshot))
    assert_equal ["oblique", true, false], slants
    assert_raises(TypeError) { GPUI::Session.new { |ui| ui.rich_text { |line| line.span("a", italic: :slanted) } }.snapshot }
  end
end
