# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "tmpdir"

class PortBindingsTest < Minitest::Test
  def test_text_style_survives_composition
    style = GPUI.style(decoration: :underline, overflow: :hidden, line_clamp: 3)
    assert_equal({ decoration: :strikethrough, overflow: :hidden, line_clamp: 3 }, style.with(decoration: :strikethrough).pixels)
    assert_equal :underline, style.decoration
    assert_equal :visible, style.merge(GPUI.style(overflow: :visible)).overflow
    [0, 65_536, 1.5, false].each { |n| assert_raises(ArgumentError) { GPUI.style(line_clamp: n) } }
    assert_raises(ArgumentError) { GPUI.style(overflow: :clip) }
    assert_raises(ArgumentError) { GPUI.style(decoration: :any) }
  end

  def test_tooltip_controls_are_tied_to_the_current_hover_target
    selected = []
    visible = GPUI.state(true)
    driver = GPUI::Testing::Driver.new do |ui|
      if visible.value
        tip = GPUI.tooltip(description: "Open preview", hoverable: true) do |body|
          body.button("Inspect") { selected << :current }
        end
        ui.button("Data", tooltip: tip) {}
      end
      ui.button("Toggle") { visible.value = !visible.value }
    end
    assert_raises(ArgumentError) { driver.press("Inspect") }
    driver.hover("Data", true).press("Inspect").hover("Data", false)
    assert_equal [:current], selected
    assert_raises(ArgumentError) { driver.press("Inspect") }
    driver.hover("Data", true).press("Toggle").press("Toggle")
    assert_raises(ArgumentError) { driver.press("Inspect") }
    assert_equal [:current], selected
  ensure
    driver&.close
  end

  def test_driver_does_not_activate_hidden_image_controls
    path = File.expand_path("../examples/gpui/media/ridge-00.png", __dir__)
    missing = GPUI.state(false)
    driver = GPUI::Testing::Driver.new do |ui|
      message = ui.image_content { |body| body.button("Retry") { missing.value = false } }
      ui.image(missing.value ? "not-present.png" : path, fallback: message)
      ui.button("Remove") { missing.value = true }
    end
    refute driver.text?("Retry")
    assert_raises(ArgumentError) { driver.press("Retry") }
    driver.press("Remove")
    assert driver.text?("Retry")
    driver.press("Retry")
    refute driver.text?("Retry")
  ensure
    driver&.close
  end

  def test_button_focus_and_hover
    seen = []
    driver = GPUI::Testing::Driver.new do |ui|
      ui.button("Over", tab_index: 3, tab_stop: false, focus: "#003355", focus_visible: "#001122",
                active: "#abcdef", on_hover: ->(value) { seen << value }) { seen << :click }
      ui.button("Disabled", disabled: true, on_hover: ->(value) { seen << value }) { seen << :click }
    end
    button = JSON.parse(driver.snapshot).fetch("children").first
    assert_equal [3, false, 0x3355, 0x1122, 0xabcdef], button.values_at("tab_index", "tab_stop", "focus", "focus_visible", "active")
    driver.hover("Over", true).hover("Over", false).press("Over")
    assert_equal [true, false, :click], seen
    assert_raises(ArgumentError) { driver.hover("Disabled", true) }
    assert_raises(TypeError) { driver.hover("Over", 1) }
    [{ tab_stop: nil }, { tab_index: -1 }, { tab_index: 1.5 }, { active: "oops" }, { on_hover: "yes" }].each do |options|
      assert_raises(ArgumentError, TypeError) { GPUI.build { |ui| ui.button("Test", **options) {} } }
    end
  ensure
    driver&.close
  end

  def test_multi_window_sandbox
    Dir.mktmpdir do |dir|
      file = File.join(dir, "pair.rb")
      File.write(file, <<~'APP')
        name = GPUI.state("Home")
        GPUI.windows do |app|
          app.window { |ui| ui.button("Move") { name.value = "Away" } }
          app.window { |ui| ui.text(name.value) }
        end
      APP
      windows = GPUI::Testing::Driver.load_windows(file)
      assert_equal 2, windows.length
      assert windows.last.text?("Home")
      windows.first.press("Move")
      assert windows.last.refresh.text?("Away")
      assert_raises(ArgumentError) { GPUI::Testing::Driver.load(file) }
    ensure
      windows&.each(&:close)
    end
  end

  def test_surface_pressure_routes_only_valid_events
    events = []
    driver = GPUI::Testing::Driver.new do |ui|
      ui.interactive(on_pressure: ->(e) { events << [e.pressure, e.stage] }) { |s| s.text("Press") }
    end
    driver.pressure(0.4).pressure(1, stage: 2).pressure(0, stage: 0)
    assert_equal [[0.4, 1], [1.0, 2], [0.0, 0]], events
    assert_raises(ArgumentError) { driver.pressure(Float::NAN) }
    assert_raises(ArgumentError) { driver.pressure(-1) }
    assert_raises(ArgumentError) { driver.pressure(1, stage: 3) }
  ensure
    driver&.close
  end
end
