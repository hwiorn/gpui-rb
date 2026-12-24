# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "gpui/testing"

class NativeShapedTest < Minitest::Test
  def test_example_renders_separate_native_probes
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/native_text.rb", __dir__))
    assert driver.text?("Waiting for shaped runs")
    assert driver.text?("Run 1   Run 2")
    assert driver.text?("Measured text\nSecond line")
    nodes = JSON.parse(driver.snapshot).fetch("children").first.fetch("children")
    runs, plain = nodes.select { |node| node["kind"] == "text_layout" }
    assert_equal "Courier", runs.dig("rich", "spans", 1, "font")
    assert_equal "sample", plain.fetch("id")
    refute_equal runs.fetch("request"), plain.fetch("request")
  ensure
    driver&.close
  end

  def test_only_painted_layout_glyphs_are_reported_by_the_driver
    driver = GPUI::Testing::Driver.new do |ui|
      %i[none background foreground both].each do |paint|
        ui.text_layout("plain-#{paint}", id: "plain-#{paint}", paint: paint) { |_report| }
        ui.rich_text_layout(id: "rich-#{paint}", paint: paint, on_layout: ->(_report) {}) do |line|
          line.span("styled-", weight: :bold)
          line.span(paint.to_s)
        end
      end
    end
    assert_equal %w[plain-foreground styled-foreground plain-both styled-both], driver.texts
  ensure
    driver&.close
  end

  def test_single_paragraph_and_style_lifetime
    delivered = []
    font = "Courier"
    session = GPUI::Session.new do |ui|
      ui.rich_text_layout(id: "title", mode: :runs, indices: [0, 2, 5], points: [[4, 5]],
                          on_layout: ->(report) { delivered << report }) do |line|
        line.span("é", weight: :bold, font: font)
        line.span("한", background: "#ffad22")
      end
    end
    read = -> { JSON.parse(session.snapshot).fetch("children") }
    first = read.call
    assert_equal 1, first.size
    item = first.first
    assert_equal "text_layout", item["kind"]
    assert_equal [0, 2, 5], item["indices"]
    assert_equal "runs", item.dig("rich", "mode")
    assert_equal "Courier", item.dig("rich", "spans", 0, "font")
    assert_equal 0xffad22, item.dig("rich", "spans", 1, "background")
    assert_equal item["request"], read.call.first["request"]
    font = "Helvetica"
    refute_equal item["request"], read.call.first["request"]
    assert_nil session.report_text("title", item["request"], "old frame")
    assert_empty delivered
  ensure
    session&.close
  end

  def test_measurement_rejects_split_grapheme_and_invalid_style
    assert_raises(ArgumentError) do
      GPUI.build do |ui|
        ui.rich_text_layout(id: "x", on_layout: ->(_) {}) { |r| r.span("e"); r.span("\u0301") }
      end
    end
    assert_raises(ArgumentError) do
      GPUI.build do |ui|
        ui.rich_text_layout(id: "x", indices: [4], on_layout: ->(_) {}) { |r| r.span("👩‍💻") }
      end
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.rich_text_layout(id: "x", mode: :bad, on_layout: ->(_) {}) { |r| r.span("a") } }
    end
  end
end
