# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class PortsControlsTest < Minitest::Test
  def open_sample(name)
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/#{name}.rb", __dir__))
  end

  def layers(kind)
    found = []
    visit = lambda do |node|
      found << node if node["kind"] == kind
      node["children"]&.each(&visit)
      visit.call(node["child"]) if node["child"]
    end
    visit.call(JSON.parse(@app.snapshot))
    found
  end

  def teardown
    @app&.close
  end

  # allium:GPUI/GpuiPorts
  def test_a11y_counter_switch_and_tasks
    app = open_sample("a11y")
    app.press("Count: 0").press("Count: 1").press("Decrease")
    assert app.text?("Count: 1")
    app.press("Reset").press("Decrease")
    assert app.text?("Count: 0")
    app.press("Enable feature")
    assert app.text?("On")
    assert app.text?("3. Ship it")
  end

  # allium:GPUI/GpuiPorts
  def test_active_state_releases_twice
    app = open_sample("active_state_bug")
    2.times do |i|
      app.press("Click me")
      assert app.text?("Clicks: #{i + 1}")
    end
  end

  # allium:GPUI/GpuiPorts
  def test_anchor_changes_edges
    app = open_sample("anchor")
    app.press("Top left")
    assert app.text?("Top left anchor")
    assert_equal ["top_left", "local", "snap"], layers("anchored").first.values_at("anchor", "position_mode", "fit")
    app.press("Right center")
    assert app.text?("Right center anchor")
    assert_equal ["right_center"], layers("anchored").map { |layer| layer.fetch("anchor") }
    refute app.text?("Top left anchor")
    app.press("Right center")
    refute app.text?("Right center anchor")
  end

  # allium:GPUI/GpuiPorts
  def test_focus_feedback
    app = open_sample("focus_visible")
    app.press("Always visible")
    assert app.text?("Activated: Always visible")
    app.press("Keyboard only")
    assert app.text?("Activated: Keyboard only")
    app.press("Both styles")
    assert app.text?("Activated: Both styles")
  end

  # allium:GPUI/GpuiPorts
  def test_nested_popovers_dismiss_in_order
    app = open_sample("popover")
    assert app.text?("Default popover")
    app.press("Open popover").press("Child popover")
    assert app.text?("Second level")
    assert_equal [0, 1, 2], layers("deferred").map { |layer| layer.fetch("priority") }
    assert_equal 1, layers("anchored").count { |layer| layer["outside"] }
    app.press("Close child")
    refute app.text?("Second level")
    assert app.text?("First level")
    app.press("Close popover")
    refute app.text?("First level")
    assert app.text?("Default popover")
  end

  # allium:GPUI/GpuiPorts
  def test_tab_stop_skip_and_group_actions
    app = open_sample("tab_stop")
    app.press("Not a tab stop")
    assert app.text?("Activated: Not a tab stop")
    app.press("Button 1")
    assert app.text?("Activated: Button 1")
    app.press("Tab index [7, 3]")
    assert app.text?("Activated: Tab index [7, 3]")
  end
end
