# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class CanvasAndInputDetailsTest < Minitest::Test
  # A one-pixel GIF.
  PIXEL = "GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xFF\xFF\xFF!\xF9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;".b
  ID = "37d8832a-2d66-02ca-b9f7-8f30a301b230"

  def teardown
    @app&.shutdown
    @driver&.close
  end

  def shapes(&draw)
    pen = GPUI::Drawing.new(40, 40)
    draw.call(pen)
    pen.finish.shapes
  end

  # allium:GPUI/CanvasImage
  def test_images_are_shapes
    image, plain = shapes do |pen|
      pen.image(1, 2, 10, 20, PIXEL, radius: 3, opacity: 0.5, grayscale: true)
      pen.image(0, 0, 5, 5, PIXEL)
    end
    assert_equal({ kind: :image, x: 1, y: 2, width: 10, height: 20, radius: 3, opacity: 0.5, grayscale: true, data: PIXEL.unpack1("H*") }, image)
    refute plain.key?(:opacity)
    [["", ArgumentError], ["not an image", ArgumentError], [nil, TypeError]].each do |bytes, error|
      assert_raises(error, bytes.inspect) { shapes { |pen| pen.image(0, 0, 5, 5, bytes) } }
    end
    assert_raises(ArgumentError) { shapes { |pen| pen.image(0, 0, 0, 5, PIXEL) } }
  end

  # allium:GPUI/CanvasClip
  def test_clips_hold_their_shapes
    clip, after = shapes do |pen|
      pen.clip(1, 2, 10, 20) do |inner|
        inner.rect(0, 0, 40, 40, fill: "#112233")
        inner.clip(3, 3, 4, 4) { |deep| deep.circle(5, 5, 9, fill: "#112233") }
      end
      pen.rect(0, 0, 5, 5, fill: "#112233")
    end
    assert_equal [:clip, 1, 2, 10, 20], clip.values_at(:kind, :x, :y, :width, :height)
    assert_equal %i[rect clip], clip.fetch(:shapes).map { |shape| shape.fetch(:kind) }
    assert_equal :rect, after.fetch(:kind)
    assert_raises(ArgumentError) { shapes { |pen| pen.clip(0, 0, 5, 5) } }
    deep = ->(pen, left) { left.zero? ? pen.rect(0, 0, 1, 1, fill: "#112233") : pen.clip(0, 0, 5, 5) { |inner| deep.call(inner, left - 1) } }
    assert_raises(ArgumentError) { shapes { |pen| deep.call(pen, 17) } }
  end

  # allium:GPUI/ClickEvents
  def test_clicks_reach_blocks_that_ask
    seen = []
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.button("Details") { |click| seen << [click.click_count, click.shift, click.keyboard] }
      ui.button("Plain") { seen << :plain }
      ui.button("Method", &seen.method(:<<))
    end
    @driver.press("Details", click_count: 2, shift: true).press("Details", keyboard: true).press("Plain")
    assert_equal [[2, true, false], [1, false, true], :plain], seen
    @driver.press("Method")
    assert_kind_of GPUI::ClickEvent, seen.last
    assert_raises(ArgumentError) { @driver.press("Plain", click_count: 0) }
  end

  # allium:GPUI/TypedCharacter
  def test_key_events_carry_the_character
    seen = []
    @app = GPUI::Windows.new
    @app.window(on_keystroke: ->(event) { seen << [event.key, event.character, event.function] }) { |ui| ui.text("x") }
    @app.open(1, 0)
    @app.keystroke(1, "1", 1, "!")
    @app.keystroke(1, "f5", 16, nil)
    @app.keystroke(1, "a", 0)
    assert_equal [["1", "!", false], ["f5", nil, true], ["a", nil, false]], seen
    event = GPUI::KeyEvent.new(:key_down, "a", false, false, false, false, false)
    assert_equal [nil, false], [event.character, event.function]
  end

  # allium:GPUI/DisplayIdentity
  # allium:GPUI/BorderlessState
  def test_displays_have_an_identity
    display = GPUI::DisplayInfo.new(index: 0, primary: true, x: 0, y: 0, width: 1, height: 1, visible: [0, 0, 1, 1], uuid: ID)
    assert_equal ID, display.uuid
    assert_equal ID, GPUI::WindowFeatures.new(display: ID).to_h.fetch(:display)
    ["", "main", ID.delete("-")].each { |bad| assert_raises(ArgumentError, bad) { GPUI::WindowFeatures.new(display: bad) } }
    window = GPUI::WindowInfo.new(x: 1, y: 2, width: 3, height: 4, scale_factor: 2.0, display: 0, active: true, fullscreen: false, maximized: false, appearance: :dark)
    refute window.borderless
  end

  # allium:GPUI/DragCursor
  def test_drag_cursor_is_a_checked_command
    @app = GPUI::Windows.new
    @app.window(on_open: lambda {
      GPUI.desktop.drag_cursor = :drag_copy
      assert_raises(ArgumentError) { GPUI.desktop.drag_cursor = :hand }
    }) { |ui| ui.text("x") }
    @app.open(1, 0)
    assert_equal [{ "kind" => "drag_cursor", "cursor" => "drag_copy" }], @app.effects.map { |_, json| JSON.parse(json) }
  end

  # allium:GPUI/TypedCharacter
  def test_driver_sends_characters_and_function_keys
    seen = []
    note = ->(event) { seen << [event.character, event.function] }
    @driver = GPUI::Testing::Driver.new(on_key_intercept: note) { |ui| ui.interactive(on_key_down: note) { |area| area.text("x") } }
    @driver.intercept("f5", function: true)
    @driver.key(:key_down, "1", shift: true, character: "!")
    assert_equal [[nil, true], ["!", false]], seen
  end
end
