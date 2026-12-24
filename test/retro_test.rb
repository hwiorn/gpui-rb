# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class RetroTest < Minitest::Test
  def setup
    example = File.expand_path("../examples/retro.rb", __dir__)
    api = GPUI.dup
    api.define_singleton_method(:run) { |**options, &view| GPUI::Session.new(**options, &view) }
    sandbox = Module.new
    sandbox.const_set(:GPUI, api)
    @session = sandbox.module_eval(File.read(example), example)
    @frame = JSON.parse(@session.snapshot)
    @session.start
  end

  def teardown
    @session&.close
  end

  def nodes(frame = @frame)
    [frame] + [*frame["children"], frame["child"]].compact.flat_map { |child| nodes(child) }
  end

  def click(*labels)
    labels.each do |label|
      node = nodes.find { |n| n["label"] == label }
      refute_nil node, label
      @frame = JSON.parse(@session.snapshot(node.fetch("id")))
    end
  end

  def keys(*values)
    values.each do |key|
      id = nodes.find { |n| n["kind"] == "interactive" }.fetch("id")
      @session.key(id, "key_down", key)
      @frame = JSON.parse(@session.snapshot)
    end
  end

  def display
    nodes.find { |n| n["kind"] == "text" && n["size"] >= 26 }.fetch("content")
  end

  # allium:GPUI/RetroCalculator
  def test_decimal_keyboard_and_backspace
    keys("1", ".", ".", "2", "6", "backspace", "+", "0", ".", "3", "enter")
    assert_equal "1.5", display
    keys("escape", "7", "*", "2", "=")
    assert_equal "14", display
  end

  def test_percentage_sign_and_tape_limit
    click("2", "5", "%", "±", "×", "4", "=")
    assert_equal "-1", display
    2.times { click("+", "1", "=") }
    assert_equal "1", display
    assert_equal ["0 + 1 = 1", "-1 + 1 = 0"], nodes.filter_map { |n| n["label"] }.grep(/ = /)
  end

  def test_zero_division_and_recovery
    click("8", "÷", "0", "=")
    assert_equal "Error", display
    click("4", "×", "2", "=")
    assert_equal "8", display
    click("AC")
    assert_equal "0", display
  end

  def test_operator_change_chaining_and_tape_recall
    click("5", "+", "×", "2", "−", "3", "=")
    assert_equal "7", display
    click("AC", "10 − 3 = 7", "+", "1", "=")
    assert_equal "8", display
    refute_includes nodes.filter_map { |n| n["label"] }, "5 × 2 = 10"
  end

  def test_centered_keycaps
    keys = nodes.select { |node| node["kind"] == "button" }
    assert_equal 20, keys.length
    keys.each do |button|
      cap = button.dig("appearance", "children", 0)
      assert_equal button["label"], cap["content"]
      assert_equal "center", cap.dig("style", "text_align")
    end
  end
end
