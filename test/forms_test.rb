# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class FormsTest < Minitest::Test
  def test_choice_keeps_selection_and_copies_names
    selected = GPUI.state("Small")
    names = ["Small", +"Large"]
    tree = GPUI.build { |ui| ui.choice("Size", selected, items: names) }
    _, first, second = tree.children.first.children
    assert_equal "[Small]", first.label
    names.last.replace("Other")
    second.click
    assert_equal "Large", selected.value
    first.click
    assert_equal "Small", selected.value
  end

  def test_stepper_clamps_repeated_clicks_at_both_bounds
    value = GPUI.state(2)
    tree = GPUI.build { |ui| ui.stepper("Count", value, min: 1, max: 5, step: 2) }
    minus, plus = tree.children.first.children.grep(GPUI::Button)
    3.times { plus.click }
    assert_equal 5, value.value
    4.times { minus.click }
    assert_equal 1, value.value
  end

  def test_progress_label_and_geometry
    [0, 0.25, 1].each do |ratio|
      tree = GPUI.build { |ui| ui.progress("Load", ratio, width: 120) }
      label, canvas = tree.children.first.children
      assert_equal "Load: #{(ratio * 100).round}%", label.content
      assert_equal 120, canvas.shapes.first.fetch(:width)
      if ratio.zero?
        assert_equal 1, canvas.shapes.size
      else
        assert_equal 120 * ratio, canvas.shapes.last.fetch(:width)
      end
    end
  end

  def test_invalid_forms_are_not_appended
    tree = GPUI.build do |ui|
      selected = GPUI.state("A")
      [[], ["A", "A"], ["B"], ["A", " "]].each do |items|
        assert_raises(ArgumentError) { ui.choice("Size", selected, items:) }
      end
      assert_raises(TypeError) { ui.choice("Size", GPUI.state(0), items: ["A"]) }
      count = GPUI.state(2)
      assert_raises(ArgumentError) { ui.stepper("N", count, min: 3, max: 4) }
      assert_raises(ArgumentError) { ui.stepper("N", count, min: 1, max: 4, step: 0) }
      assert_raises(TypeError) { ui.stepper("N", count, min: 1, max: 4, step: 0.5) }
      [Float::NAN, Float::INFINITY, -0.1, 1.1].each do |ratio|
        assert_raises(ArgumentError) { ui.progress("Load", ratio) }
      end
      assert_raises(ArgumentError) { ui.progress("Load", 0, width: 0) }
      assert_raises(TypeError) { ui.progress("Load", "100%") }
    end
    assert_empty tree.children
  end
end
