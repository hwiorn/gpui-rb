# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class NativeTextTest < Minitest::Test
  def test_identity_and_runs
    session = GPUI::Session.new do |ui|
      ui.text("Title", id: "heading")
      ui.text("Separator", accessible: false)
      ui.rich_text(mode: :runs) { |r| r.span("Caption", font: "Arial", background: "#abcdef") }
    end
    title, decoration, rich = JSON.parse(session.snapshot).fetch("children")
    assert_equal "heading", title.fetch("id")
    refute decoration.fetch("accessible")
    assert_equal "runs", rich.fetch("mode")
    assert_equal "Arial", rich["spans"][0]["font"]
    assert_equal 0xabcdef, rich["spans"][0]["background"]
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.text("!", id: "a", accessible: false) } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.text("!", id: "") } }
  end

  def test_measurement_and_boundary
    reports = []
    session = GPUI::Session.new do |ui|
      ui.text_layout("éX", id: "line", indices: [0, 2], points: [[1.5, 2]], paint: :foreground) { |r| reports << r }
    end
    frame = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "foreground", frame["paint"]
    assert_equal [0, 2], frame["indices"]
    assert_empty reports
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.text_layout("éX", id: "line", indices: [1]) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.text_layout("X", id: "line", points: [[Float::INFINITY, 1]]) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.text_layout("X", id: "line", paint: :bad) {} } }
    assert_raises(ArgumentError) do
      GPUI::Session.new { |ui| 2.times { ui.text_layout("a", id: "line") {} } }.snapshot
    end
  end

  def test_report_wire_deduplication_and_ranges
    reports = []
    session = GPUI::Session.new do |ui|
      ui.text_layout("abc", id: "line", highlights: [[0, 2, "#ff2277"]]) { |metrics| reports << metrics }
    end
    token = JSON.parse(session.snapshot).fetch("children").first.fetch("request")
    wire = JSON.generate(bounds: [0, 0, 20, 15], length: 3, line_height: 15, text: "abc",
                         wrapped_text: "abc", lines: [[3, 20, 10, 5, 0]], hits: [], positions: [], line_indices: [])
    session.report_text("line", token, wire)
    assert_nil session.report_text("line", token, wire)
    assert_equal ["abc"], reports.map(&:text)
    assert_predicate reports.first.lines.first, :frozen?
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.text_layout("é", id: "x", highlights: [[1, 2, "#ffaabb"]]) {} }
    end
  end

  def test_stale_layout_after_redraw_and_remount
    content = "before"
    delivered = []
    session = GPUI::Session.new(on_resize: ->(*) {}) do |ui|
      ui.text_layout(content, id: "left") { |r| delivered << r.text } if content
      ui.text_layout("fixed", id: "right") { |r| delivered << r.text }
    end
    session.start
    tokens = -> { JSON.parse(session.snapshot)["children"].to_h { |node| [node["id"], node.fetch("request")] } }
    wire = lambda do |text|
      JSON.generate(bounds: [0, 0, 20, 15], length: text.bytesize, line_height: 15, text:, wrapped_text: text,
                    lines: [[text.bytesize, 20, 10, 5, 0]], hits: [], positions: [], line_indices: [])
    end
    initial = tokens.call
    assert_equal initial, tokens.call
    content = "after"
    changed = tokens.call
    refute_equal initial["left"], changed["left"]
    assert_nil session.report_text("left", initial["left"], wire.call("before"))
    assert_empty delivered
    session.report_text("left", changed["left"], wire.call("after"))
    session.report_text("right", initial["right"], wire.call("fixed"))
    assert_equal ["after", "fixed"], delivered
    assert_nil session.report_text("left", changed["left"], wire.call("after"))
    session.resize(450, 300)
    resized = tokens.call
    refute_equal changed["left"], resized["left"]
    assert_nil session.report_text("left", changed["left"], "stale")
    session.report_text("left", resized["left"], wire.call("after"))
    content = nil
    tokens.call
    content = "after"
    remounted = tokens.call
    refute_equal resized["left"], remounted["left"]
    assert_nil session.report_text("left", resized["left"], "stale")
    session.report_text("left", remounted["left"], wire.call("after"))
    assert_equal ["after", "fixed", "after", "after"], delivered
  end

  def test_reject_split_graphemes
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.text_layout("e\u0301", id: "a", indices: [1]) {} }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.text_layout("👩‍💻", id: "b", highlights: [[0, 4, "#ffffff"]]) {} }
    end
  end

  def test_hover_actions
    events = []
    session = GPUI::Session.new do |ui|
      ui.interactive_text do |line|
        line.link("Go", tooltip: "Details", on_hover: ->(active) { events << active }) { events << :click }
      end
    end
    link = JSON.parse(session.snapshot).fetch("children").first["links"].first
    assert_equal "Details", link["tooltip"]
    %w[enter enter leave id].each do |action|
      link = JSON.parse(session.snapshot(link.fetch(action))).fetch("children").first["links"].first
    end
    assert_equal [true, false, :click], events
  end
end
