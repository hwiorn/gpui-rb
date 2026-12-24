# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "gpui/testing"

# allium:GPUI/GpuiPorts
class PortsTextTest < Minitest::Test
  def example(name)
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/#{name}.rb", __dir__))
  end

  def teardown
    @app&.close
  end

  def nodes(node = JSON.parse(@app.snapshot))
    [node] + node.fetch("children", []).flat_map { |child| nodes(child) }
  end

  def test_input
    app = example("input")
    app.fill("Type here...", "a👩‍💻").key(:key_down, "right", shift: true)
    assert app.text?("2 graphemes")
    assert app.text?("Edited · 12 bytes")
    assert app.submit("Type here...").text?("Submitted · 12 bytes")
    assert app.text?("Shift + right")
    app.press("Reset")
    refute app.text?("a👩‍💻")
    refute app.text?("Shift + right")
    assert app.text?("0 graphemes")
  end

  def test_text
    app = example("text")
    assert app.text?("⣝⣑")
    assert app.texts.any? { |line| line.include?("👩‍💻") }
    specimens = nodes.select { |node| node["content"] == "The quick brown fox jumps over the lazy dog" }
    assert_equal 9, specimens.map { |node| node.fetch("size") }.uniq.size
    assert_equal 18, specimens.size
    app.press("Lilex").press(".SystemUIFont")
    assert nodes.any? { |node| node.dig("style", "font") == "Menlo" }
  end

  def test_text_layout
    app = example("text_layout")
    %w[Center Right Left].each do |label|
      app.press_link(label)
      sample = nodes.find { |node| node["content"] == "Alignment preview" }
      assert_equal label.downcase, sample.dig("style", "text_align")
    end
    %w[left center right].each do |alignment|
      label = nodes.find { |node| node["content"] == "Text #{alignment}" }
      assert_equal alignment, label.dig("style", "text_align")
    end
    %w[underline strikethrough].each do |decoration|
      assert_equal 3, nodes.count { |node| node.dig("style", "decoration") == decoration }
    end
    spans = nodes.find { |node| node["kind"] == "rich_text" }.fetch("spans")
    assert_equal "ABCD", spans.map { |span| span["content"] }.join
    assert_equal "bold", spans.fetch(0).fetch("weight")
    assert spans.fetch(2).fetch("italic")
  end

  def test_text_wrapper
    app = example("text_wrapper")
    assert app.texts.any? { |line| line.include?("pneumonoultramicroscopicsilicovolcanoconiosis") }
    assert nodes.any? { |node| node.dig("style", "truncate") }
    assert nodes.any? { |node| node.dig("style", "line_clamp") == 2 && node.dig("style", "truncate") }
    assert nodes.any? { |node| node.dig("style", "line_clamp") == 3 && !node.dig("style", "truncate") }
    assert app.texts.any? { |line| line.start_with?("ELLIPSIS 2 lines:") }
    assert app.texts.any? { |line| line.start_with?("TRUNCATE 3 lines:") }
  end

  def test_view_example
    app = example("view_example")
    assert app.text?("me@example.com")
    assert app.text?("multi\nline")
    app.fill("Name", "Alex").fill("Email", "new@example.com").fill("Bio", "Two\nlines")
    app.fill("Owned", "a👨‍👩‍👧‍👦").fill("Notes", "α\n🙂")
    %W[Alex new@example.com Two\nlines a👨‍👩‍👧‍👦 α\n🙂].each { |value| assert app.text?(value) }
    app.press("End", occurrence: 1)
    assert app.text?("Cursor @ 3")
    app.press("Start", occurrence: 0)
    assert app.text?("Cursor @ 0")
    assert app.text?("Cursor @ 3")
  end
end
