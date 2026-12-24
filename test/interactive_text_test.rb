# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "gpui/testing"

# allium:GPUI/ElementAudit
class InteractiveTextTest < Minitest::Test
  def driver(log)
    GPUI::Testing::Driver.new do |ui|
      generation = log.size
      ui.button("Before") { log << :before }
      ui.interactive_text do |line|
        line.span("🙂 ")
        line.link("e\u0301") { log << [:first, generation] }
        line.span(" or ")
        line.link("e\u0301", color: "#aabbcc") { log << [:last, generation] }
      end
      ui.button("After") { log << :after }
    end
  end

  def test_utf8_ranges_and_current_session
    a, b = [], []
    left = driver(a)
    right = driver(b)
    assert left.text?("🙂 e\u0301 or e\u0301")
    links = JSON.parse(left.snapshot).fetch("children")[1].fetch("links")
    assert_equal [[5, 8], [12, 15]], links.map { |link| link.values_at("start", "end") }
    ids = links.map { |link| link.fetch("id") }
    assert_equal 2, ids.uniq.size
    assert_empty ids & [0, 1]
    assert_equal 0xaabbcc, links.last.fetch("color")
    assert_raises(ArgumentError) { left.press_link("e\u0301") }
    assert_raises(ArgumentError) { left.press_link(" or ") }
    left.press("Before").press_link("e\u0301", occurrence: 1).press("After")
    right.press_link("e\u0301", occurrence: 0)
    assert_equal [:before, [:last, 1], :after], a
    assert_equal [[:first, 0]], b
  ensure
    left&.close
    right&.close
  end

  def test_invalid_links
    invalid = [
      ->(line) { line.span("Nothing to click") },
      ->(line) { line.link("No action") },
      ->(line) { line.link("") {} },
      ->(line) { line.link("Bad color", color: "none") {} },
      ->(line) { line.link("x" * 262_145) {} },
      ->(line) { line.link("e") {}; line.span("\u0301") },
      ->(line) { line.span("👩‍"); line.link("💻") {} },
      ->(line) { line.link("\xff") {} }
    ]
    invalid.each do |build|
      assert_raises(ArgumentError) { GPUI::Testing::Driver.new { |ui| ui.interactive_text(&build) } }
    end
    assert_raises(ArgumentError) { GPUI::Testing::Driver.new { |ui| ui.interactive_text(size: 0) {} } }
  end

  def test_callback_errors_propagate
    app = GPUI::Testing::Driver.new do |ui|
      ui.interactive_text { |line| line.link("Try") { raise "callback error" } }
    end
    assert_equal "callback error", assert_raises(RuntimeError) { app.press_link("Try") }.message
  ensure
    app&.close
  end
end
