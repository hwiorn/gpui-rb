# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class AccessibilityTest < Minitest::Test
  # allium:GPUI/GpuiPorts
  def test_accessible_actions_use_the_existing_route
    count = GPUI.state(0)
    session = GPUI::Session.new do |ui|
      spin = GPUI::Accessibility.spin_button(value: count.value, min: 0,
                                             on_increment: -> { count.value += 1 },
                                             on_decrement: -> { count.value = [0, count.value - 1].max })
      ui.button("Count", a11y: spin) { count.value += 1 }
      ui.button("Disabled", disabled: true, a11y: spin) { flunk }
    end
    first, disabled = JSON.parse(session.snapshot).fetch("children")
    info = first.fetch("a11y")
    assert_equal "spin_button", info.fetch("role")
    assert_equal 0, info.fetch("min")
    refute disabled.fetch("a11y").key?("increment")
    next_info = JSON.parse(session.snapshot(info.fetch("increment"))).dig("children", 0, "a11y")
    assert_equal 1, next_info.fetch("value")
    session.snapshot(next_info.fetch("decrement"))
    assert_equal 0, count.value
  end

  # allium:GPUI/GpuiPorts
  def test_switch_inside_tab_group
    enabled = GPUI.state(false)
    session = GPUI::Session.new do |ui|
      ui.tab_group(6) do |bar|
        bar.button("Switch", tab_index: 1, a11y: GPUI::Accessibility.switch(enabled.value)) do
          enabled.value = !enabled.value
        end
      end
    end
    group = JSON.parse(session.snapshot).fetch("children").first
    assert_equal 6, group.fetch("tab_index")
    button = group.dig("child", "children", 0)
    assert_equal({ "role" => "switch", "toggled" => false }, button.fetch("a11y"))
    after = JSON.parse(session.snapshot(button.fetch("id")))
    assert_equal true, after.dig("children", 0, "child", "children", 0, "a11y", "toggled")
  end

  # allium:GPUI/GpuiPorts
  def test_invalid_metadata
    assert_raises(TypeError) { GPUI::Accessibility.switch(1) }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.tab_group(-1) {} } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.button("Bad", a11y: {}) {} } }
    [-1, Float::INFINITY, Float::NAN].each do |value|
      assert_raises(ArgumentError) do
        GPUI::Accessibility.spin_button(value:, min: 0, on_increment: -> {}, on_decrement: -> {})
      end
    end
  end
end
