# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

class NativeDecorTest < Minitest::Test
  def teardown
    @session&.close
  end

  # allium:GPUI/UniformRows
  def test_same_generation_can_repaint_new_ranges_without_publishing_scroll_state
    observed = []
    mount GPUI::UniformListDecoration.new { |draw, view|
      observed << [view.first, view.limit, view.frozen?]
      draw.rect(0, view.row_y(view.first), 3, 7, fill: "#265fa8")
    }
    assert_nil @handle.snapshot
    assert_equal 0.0, compute.dig("shapes", 0, "y")
    assert_equal(-4.0, compute(first: 10, offset_y: -204.0).dig("shapes", 0, "y"))
    assert_equal [[0, 4, true], [10, 14, true]], observed
    assert_nil @handle.snapshot
    refute @session.busy?
  end

  def test_invalid_owner_generation_and_closed_window_do_not_invoke_a_callback
    mount GPUI::UniformListDecoration.new { flunk "stale decoration" }
    assert_nil @session.uniform_decoration(@id, @generation, @owner + 1, "invalid")
    assert_nil @session.uniform_decoration(@id + 1, @generation, @owner, "invalid")
    @session.snapshot
    assert_nil @session.uniform_decoration(@id, @generation, @owner, "invalid")
    @session.close
    assert_nil @session.uniform_decoration(@id, @generation + 1, @owner, "invalid")
  end

  def test_reactive_reads_survive_but_state_mutations_and_window_effects_are_forbidden
    accent = GPUI.state("#265fa8")
    mount GPUI::UniformListDecoration.new { |draw, _| draw.rect(0, 0, 10, 10, fill: accent.value) }
    assert_equal 0x265fa8, compute.dig("shapes", 0, "color")
    accent.value = "#ffffff"
    assert @session.busy?
    assert_equal 0xffffff, compute.dig("shapes", 0, "color")

    mount GPUI::UniformListDecoration.new { accent.value = "#000000" }
    assert_raises(RuntimeError) { compute }
    assert_equal "#ffffff", accent.value
    mount GPUI::UniformListDecoration.new { GPUI.desktop.close }
    assert_raises(RuntimeError) { compute }
    assert_empty @session.drain_effects
    mount GPUI::UniformListDecoration.new { @handle.scroll_to_bottom }
    assert_raises(RuntimeError) { compute }
    assert_nil Thread.current[:gpui_dependencies]
  end

  def test_passive_overlay_composes_text_and_drawing_without_registering_actions
    mount GPUI::UniformListDecoration.overlay { |ui, view|
      ui.row do |line|
        line.text("First #{view.logical_scroll_top_index}")
        line.canvas(width: 12, height: 12) { |draw| draw.circle(4, 4, 3, fill: "#265fa8") }
      end
    }
    node = compute(first: 3)
    assert_equal "column", node.fetch("kind")
    assert_equal "row", node.dig("children", 0, "kind")
    content = node.dig("children", 0, "children")
    assert_equal "First 3", content.dig(0, "content")
    assert_equal "circle", content.dig(1, "shapes", 0, "kind")
  end

  def test_rejects_interactive_empty_and_oversize_overlays
    assert_raises(ArgumentError) { GPUI::UniformListDecoration.overlay }
    mount GPUI::UniformListDecoration.overlay { |ui, _| ui.button("No") { flunk } }
    assert_raises(ArgumentError) { compute }
    mount GPUI::UniformListDecoration.overlay { |_ui, _| }
    assert_raises(ArgumentError) { compute }
    mount GPUI::UniformListDecoration.overlay { |ui, _| 129.times { ui.text("x") } }
    assert_raises(ArgumentError) { compute }
    mount GPUI::UniformListDecoration.new { |draw, _|
      2049.times { draw.rect(0, 0, 1, 1, fill: "#ffffff") }
    }
    assert_raises(ArgumentError) { compute }
  end

  def test_malformed_measurements_fail_before_drawing
    mount GPUI::UniformListDecoration.new { flunk "invalid range" }
    assert_raises(ArgumentError) { compute(first: 98) }
    assert_raises(ArgumentError) { compute(first: -1) }
    assert_raises(ArgumentError) { compute(offset_y: "bad") }
    assert_raises(ArgumentError) { compute(scrollable: 1) }
    assert_raises(ArgumentError) { compute(content_height: -5.0) }
    assert_raises(ArgumentError) { compute(scrolled_to_end: "yes") }
  end

  def test_total_budgets_apply_across_nested_content
    mount GPUI::UniformListDecoration.overlay { |ui, _|
      ui.text("x" * 1_048_576)
    }
    assert_raises(ArgumentError) { compute }
    mount GPUI::UniformListDecoration.overlay { |ui, _|
      2.times do
        ui.canvas(width: 20, height: 20) do |pen|
          1025.times { pen.circle(4, 4, 2, fill: "#265fa8") }
        end
      end
    }
    assert_raises(ArgumentError) { compute }
    nested = ->(ui, levels) { levels.zero? ? ui.text("x") : ui.column { |child| nested.call(child, levels - 1) } }
    mount GPUI::UniformListDecoration.overlay { |ui, _| nested.call(ui, 8) }
    assert_raises(ArgumentError) { compute }
  end

  def test_example_switches_between_row_marks_and_a_visible_range_label
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/native_uniform.rb", __dir__))
    driver.press("Range label")
    assert driver.text?("Row marks")
    driver.press("Row marks")
    assert driver.text?("Range label")
  ensure
    driver&.close
  end

  private

  def mount(decoration)
    @session&.close
    @handle = GPUI::UniformListScrollHandle.new
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 100, height: 80, row_height: 20, track_scroll: @handle,
                      decoration:) { |row, i| row.text(i.to_s) }
    end
    node = JSON.parse(@session.snapshot).dig("children", 0)
    @generation = node.fetch("generation")
    @id = node.fetch("id")
    @owner = node.dig("uniform", "owner")
    @session.start
  end

  def compute(first: 0, offset_y: -20.0 * first, scrollable: true, content_height: 2000.0, scrolled_to_end: false)
    json = JSON.generate(first:, limit: first + 4, count: 100, row_height: 20.0, width: 240.0, height: 80.0,
                         offset_x: 0.0, offset_y:, content_width: 240.0, content_height:,
                         y_flipped: false, scrollable:, scrolled_to_end:)
    JSON.parse(@session.uniform_decoration(@id, @generation, @owner, json))
  end
end
