# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "tempfile"

class HarnessTest < Minitest::Test
  def mount(**options, &render)
    @driver = GPUI::Testing::Driver.new(**options, &render)
  end

  def teardown
    @driver&.close
  end

  def load_app(source)
    Tempfile.create(["app", ".rb"]) do |file|
      file.write(source)
      file.flush
      @driver = GPUI::Testing::Driver.load(file.path)
    end
  end

  def test_capture_is_namespaced_and_preserves_bindings
    method = GPUI.method(:run)
    driver = load_app(<<~APP)
      require "gpui"
      DriverSampleTitle = "Start"
      label = GPUI.state(DriverSampleTitle)
      GPUI.run(title: DriverSampleTitle) do |ui|
        ui.text(label.value)
        ui.button("Next") { label.value = "Done" }
      end
    APP
    refute Object.const_defined?(:DriverSampleTitle)
    assert_equal method, GPUI.method(:run)
    assert driver.text?("Start")
    assert driver.press("Next").text?("Done")
  end

  def test_capture_rejects_unusable_scripts_and_restores_the_caller
    assert_raises(ArgumentError) { load_app("require 'gpui'") }
    assert_raises(ArgumentError) { load_app("GPUI.app {}; GPUI.run {}") }
    assert_raises(ArgumentError) { load_app("GPUI.windows { |w| w.window {} }") }
    assert_raises(ArgumentError) { load_app("GPUI::Testing::Driver.load(__FILE__)") }
    assert_raises(ArgumentError) { load_app("GPUI.app { GPUI.app {} }") }
    assert_raises(SyntaxError) { load_app("GPUI.run(") }
    assert_equal "oops", assert_raises(RuntimeError) { load_app('GPUI.run {}; raise "oops"') }.message
    assert load_app('GPUI.app { |ui| ui.text("Open") }').text?("Open")
  end

  def test_ambiguous_buttons_require_zero_based_occurrence
    clicks = []
    driver = mount { |ui| 2.times { |i| ui.button("Next") { clicks << i } } }
    assert_raises(ArgumentError) { driver.press("Next") }
    [-1, 2, "1"].each do |bad|
      assert_raises(ArgumentError) { driver.press("Next", occurrence: bad) }
    end
    driver.press("Next", occurrence: 1).press("Next", occurrence: 0)
    assert_equal [1, 0], clicks
  end

  def test_command_uses_current_window_context_and_rebuilds
    label = GPUI.state("Ready")
    commands = GPUI::Commands.new.register(:save, shortcut: "cmd-s") do
      GPUI.desktop.notify("Saved")
      label.value = "Done"
    end
    driver = mount(commands:) { |ui| ui.text(label.value) }
    assert driver.command(:save).text?("Done")
    assert_equal "Saved", JSON.parse(driver.snapshot).dig("notice", "text")
    assert_raises(KeyError) { driver.command(:missing) }
  end

  def test_open_render_and_press_only_current_controls
    count = GPUI.state(0)
    renders = 0
    driver = mount(title: "Sample", on_open: -> { count.value = 1 }) do |ui|
      renders += 1
      ui.fade do |page|
        page.rich_text { |run| run.span("Count: "); run.span(count.value.to_s) }
        page.button("+#{count.value}") { count.value += 1 }
      end
    end
    assert_equal "Sample", JSON.parse(driver.snapshot).dig("window", "title")
    assert_equal ["Count: 1", "+1"], driver.texts
    before = renders
    assert_same driver, driver.press("+1")
    assert_equal before + 1, renders
    assert driver.text?("Count: 2")
    refute driver.text?("Count")
    assert_raises(ArgumentError) { driver.press("+1") }
    count.value = 7
    assert driver.refresh.text?("+7")
  end

  def test_unsafe_selectors_do_not_dispatch
    driver = mount do |ui|
      ui.button("Locked", disabled: true) { flunk }
      2.times do
        ui.button("Shared") { flunk }
        ui.input(GPUI.state(""), placeholder: "Shared")
      end
      ui.input(GPUI.state("x"), read_only: true, placeholder: "Locked")
    end
    %w[Locked Shared Missing].each do |label|
      assert_raises(ArgumentError) { driver.press(label) }
      assert_raises(ArgumentError) { driver.fill(label, "y") }
      assert_raises(ArgumentError) { driver.submit(label) }
    end
  end

  def test_real_change_and_submit_callbacks
    value = GPUI.state("")
    events = []
    driver = mount do |ui|
      ui.input(value, placeholder: "Name", on_change: ->(s) { events << s },
               on_submit: ->(s) { events << "sent:#{s}" })
    end
    assert driver.text?("Name")
    driver.fill("Name", "한글").fill("Name", "한글").submit("Name")
    assert_equal ["한글", "sent:한글"], events
    assert driver.text?("한글")
    refute driver.text?("Name")
  end

  def test_uses_fresh_generation_and_does_not_eagerly_read_rows
    selected = GPUI.state(0)
    activations = []
    model = GPUI::TableModel.new(["Item"], count: 9000) { flunk }
    driver = mount do |ui|
      ui.virtual_table(model)
      ui.column { |list| list.virtual_table(model, selected:) { |i| activations << i } }
      ui.text(selected.value.to_s)
    end
    assert_raises(ArgumentError) { driver.select_row(0) }
    assert_raises(IndexError) { driver.select_row(9000, table: 1) }
    assert_raises(IndexError) { driver.activate_row(0, table: -1) }
    assert driver.select_row(70, table: 1).text?("70")
    assert_empty activations
    assert driver.activate_row(71, table: 1).text?("71")
    assert_equal [71], activations
    assert_equal 71, JSON.parse(driver.snapshot).dig("children", 1, "children", 0, "selected")
  end

  def test_resizing_and_close
    sizes = []
    driver = mount(on_resize: ->(w, h) { sizes << "#{w}x#{h}" }) { |ui| ui.text(sizes.last || "-") }
    assert driver.resize(320, 240).resize(320, 240).text?("320x240")
    assert_equal ["320x240"], sizes
    refute driver.closed?
    2.times { driver.close }
    assert driver.closed?
    assert_raises(IOError) { driver.snapshot }
    assert_raises(IOError) { driver.press("Missing") }
  end

  def test_failed_callback_preserves_error_and_closes
    driver = mount { |ui| ui.button("Fail") { raise "handler failed" } }
    error = assert_raises(RuntimeError) { driver.press("Fail") }
    assert_equal "handler failed", error.message
    assert driver.closed?
  end
end
