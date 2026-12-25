# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

# allium:GPUI/MarksExample
class MarksExampleTest < Minitest::Test
  def setup
    @driver = GPUI::Testing::Driver.load(File.expand_path("../examples/marks.rb", __dir__))
  end

  def teardown = @driver&.close

  def shapes
    found = []
    visit = lambda do |node|
      case node
      when Hash
        found << node if node.key?("kind")
        node.each_value(&visit)
      when Array then node.each(&visit)
      end
    end
    visit.call(JSON.parse(@driver.snapshot))
    found
  end

  # Inspect commands before the headless driver discards them.
  def commands(label)
    button = @driver.send(:find_control, "button", "label", label, nil)
    session = @driver.instance_variable_get(:@session)
    session.snapshot(button.fetch("id"))
    session.drain_effects.map { |json| JSON.parse(json) }
  end

  def describe_window(**details)
    @driver.press("Describe window")
    @driver.reply(:window_info, GPUI::WindowInfo.new(x: 1, y: 2, width: 300, height: 200, scale_factor: 2.0, display: 0, active: true,
                                                     fullscreen: false, maximized: true, appearance: :dark, inner: [1, 2, 300, 200], **details))
    @driver.texts.find { |text| text.start_with?("Frame:") }
  end

  # allium:GPUI/MarksExample
  def test_every_new_mark_is_drawn
    drawn = shapes
    of = ->(kind) { drawn.select { |shape| shape["kind"] == kind } }
    borders = of.call("rect").filter_map { |shape| shape["border"] }
    assert_equal [[[2, 2, 2, 2], false], [[2, 2, 2, 2], true], [[1, 1, 6, 1], false]], borders.map { |border| border.values_at("widths", "dashed") }
    assert_equal [[nil, nil], [36, 0.6]], of.call("svg").map { |shape| shape.values_at("rotation", "opacity") }
    assert_equal [true], of.call("underline").map { |shape| shape["wavy"] }
    labels = of.call("text").filter_map { |shape| shape["decoration"] if shape["decoration"].is_a?(Hash) }
    assert_equal [["underline", false], ["underline", true], ["strikethrough", false]], labels.map { |line| line.values_at("line", "wavy") }
    # The label comes first and still ends up on the box, which only a layer does.
    assert_equal %w[text rect], of.call("layer").fetch(0).fetch("shapes").map { |shape| shape["kind"] }
  end

  # allium:GPUI/MarksExample
  def test_the_picture_and_oblique_text_are_shown
    nodes = shapes
    picture = nodes.find { |node| node["kind"] == "image" }
    assert picture.fetch("bytes").start_with?("P6".unpack1("H*"))
    slanted = nodes.select { |node| node["style"].is_a?(Hash) && node["style"]["italic"] == "oblique" }
    assert_equal ["Oblique text"], slanted.map { |node| node["content"] }
  end

  # allium:GPUI/MarksExample
  def test_clicks_are_described
    @driver.press("Click me", x: 12.4, y: 30, click_count: 2)
    assert_includes @driver.texts, "Mouse at 12, 30, click 2"
    @driver.press("Click me", x: 1, y: 2, first_focus: true)
    assert_includes @driver.texts, "Mouse at 1, 2, click 1, which also activated the window"
    @driver.press("Click me", key: :space, x: 1, y: 2)
    assert_includes @driver.texts, "Key space at 1, 2"
  end

  # allium:GPUI/MarksExample
  def test_the_window_is_described
    assert_equal "Frame: server, returns to: unknown, inner: 1, 2, 300, 200, tiled: none", describe_window
    assert_equal "Frame: client, returns to: 5, 6, 7, 8, inner: 1, 2, 300, 200, tiled: top, left",
                 describe_window(decorations: :client, restore: [5, 6, 7, 8], tiled: %i[top left])
  end

  # allium:GPUI/MarksExample
  def test_the_cursor_switches_back
    @driver.press("Crosshair cursor")
    assert_includes @driver.texts, "Window cursor: crosshair"
    @driver.press("Normal cursor")
    assert_includes @driver.texts, "Window cursor: normal"
  end

  # allium:GPUI/MarksExample
  def test_window_buttons_send_their_command
    assert_equal [{ "kind" => "window_cursor", "cursor" => "crosshair" }], commands("Crosshair cursor")
    assert_equal [{ "kind" => "window_cursor", "cursor" => nil }], commands("Normal cursor")
    assert_equal ["maximize"], commands("Maximize").map { |command| command["kind"] }
  end
end
