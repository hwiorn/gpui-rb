# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

class TransitionTest < Minitest::Test
  def test_stable_key_across_target_changes
    target = 0
    values = [0.0, 1.0, 0.6]
    session = GPUI::Session.new do |ui|
      ui.spring(key: "dot", target: target, damping: 14) { |box| box.text("Dot") }
      ui.opacity_sequence(key: "label", values: values, duration_ms: 250) { |box| box.text("Label") }
    end
    first, chain = JSON.parse(session.snapshot).fetch("children")
    assert_equal ["spring", "dot", 0, "left"], first.values_at("effect", "key", "target", "property")
    assert_equal "Label", chain.dig("child", "children", 0, "content")
    target = 196
    changes = JSON.parse(session.update(nil)).fetch("patch")
    assert_equal [0], changes.map(&:first)
    assert_equal ["dot", 196], changes.first.last.values_at("key", "target")
    node = GPUI.build { |ui| ui.opacity_sequence(key: "test", values: values, duration_ms: 100) {} }
    values.clear
    assert_equal [0.0, 1.0, 0.6], node.children.first.values
  end

  def test_bounds
    GPUI.build do |ui|
      [{key: ""}, {key: "x" * 65}, {target: Float::NAN}, {property: :unknown},
       {damping: 0}, {damping: 65}, {target: -1, property: :width}].each do |bad|
        assert_raises(ArgumentError) { ui.spring(key: "x", target: 1, **bad) {} }
      end
      [[0], [2, 0], [1, Float::NAN], [0] * 34].each do |bad|
        assert_raises(ArgumentError) { ui.opacity_sequence(key: "y", values: bad, duration_ms: 200) {} }
      end
    end
    assert_raises(ArgumentError) do
      GPUI::Session.new { |ui| 2.times { ui.spring(key: "duplicate", target: 1) {} } }.snapshot
    end
  end
end
