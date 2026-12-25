# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class InputAndWindowDetailsTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/ClickPlace
  def test_clicks_know_their_place_and_key
    mouse = GPUI::ClickEvent.from(2, 1, nil, [3.5, 4.0], true)
    assert_equal [2, true, false, 3.5, 4.0, nil, true], [mouse.click_count, mouse.shift, mouse.keyboard, mouse.x, mouse.y, mouse.key, mouse.first_focus]
    space = GPUI::ClickEvent.from(1, 0, "space", [0.0, 9.0], false)
    assert_equal [true, :space, 9.0], [space.keyboard, space.key, space.y]
    command = GPUI::ClickEvent.new
    assert_equal [nil, nil, nil, false], [command.x, command.y, command.key, command.first_focus]
    assert_equal :enter, GPUI::ClickEvent.new(keyboard: true).key
    assert GPUI::ClickEvent.new(key: :space).keyboard
    assert_raises(ArgumentError) { GPUI::ClickEvent.new(clik_count: 2) }
    assert_raises(ArgumentError) { GPUI::ClickEvent.new(keyboard: false, key: :space) }
    assert_raises(ArgumentError) { GPUI::ClickEvent.new(keyboard: true, key: nil) }
  end

  # allium:GPUI/ClickPlace
  def test_driver_clicks_can_have_a_place
    seen = []
    @driver = GPUI::Testing::Driver.new { |ui| ui.button("Save") { |click| seen << [click.x, click.y, click.key] } }
    @driver.press("Save", x: 5, y: 6).press("Save", key: :space).press("Save", keyboard: true).press("Save")
    assert_equal [[5, 6, nil], [nil, nil, :space], [nil, nil, :enter], [nil, nil, nil]], seen
    assert_raises(ArgumentError) { @driver.press("Save", key: :tab) }
    assert_raises(ArgumentError) { @driver.press("Save", x: 5) }
    assert_raises(ArgumentError) { @driver.press("Save", keyboard: true, key: nil) }
    assert_raises(TypeError) { @driver.press("Save", x: "a", y: "b") }
    assert_raises(ArgumentError) { @driver.press("Save", x: 0.0 / 0, y: 1) }
  end

  # allium:GPUI/ClickPlace
  def test_driver_clicks_can_activate_the_window
    seen = []
    @driver = GPUI::Testing::Driver.new { |ui| ui.button("Save") { |click| seen << click.first_focus } }
    @driver.press("Save", first_focus: true).press("Save")
    assert_equal [true, false], seen
  end

  # allium:GPUI/WindowCursor
  def test_window_cursor_is_a_checked_command
    @app = GPUI::Windows.new
    @app.window(on_open: lambda {
      GPUI.desktop.window_cursor = :crosshair
      GPUI.desktop.window_cursor = nil
      assert_raises(ArgumentError) { GPUI.desktop.window_cursor = :hand }
    }) { |ui| ui.text("x") }
    @app.open(1, 0)
    assert_equal [{ "kind" => "window_cursor", "cursor" => "crosshair" }, { "kind" => "window_cursor", "cursor" => nil }],
                 @app.effects.map { |_, json| JSON.parse(json) }
  end

  # allium:GPUI/WindowPlacement
  def test_window_info_describes_the_frame
    info = GPUI::WindowInfo.new(x: 1, y: 2, width: 3, height: 4, scale_factor: 2.0, display: 0, active: true, fullscreen: false,
                                maximized: false, appearance: :dark)
    assert_equal [nil, nil, :server, []], [info.restore, info.inner, info.decorations, info.tiled]
    assert_predicate info.tiled, :frozen?
  end
end
