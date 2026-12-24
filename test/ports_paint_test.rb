# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class PortsPaintTest < Minitest::Test
  def open_demo(name)
    @driver = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/#{name}.rb", __dir__))
  end

  def teardown
    @driver&.close
  end

  def shapes(kind)
    list = []
    visit = lambda do |value|
      case value
      when Array then value.each(&visit)
      when Hash
        list << value if value["kind"] == kind
        value.each_value(&visit)
      end
    end
    visit.call(JSON.parse(@driver.snapshot))
    list
  end

  def test_animation
    ui = open_demo("animation")
    assert_equal ["title"], shapes("transition").select { |s| s["effect"] == "opacity_sequence" }.map { |s| s["key"] }
    2.times { ui.pointer(:press, x: 10, y: 12) }
    assert ui.texts.any? { |t| t.include?("Target phase 2") }
    assert_equal 196, shapes("transition").find { |s| s["key"] == "position" }.fetch("target")
    ui.pointer(:press, surface: 1, x: 224, y: 4)
    assert ui.texts.any? { |t| t.include?("32.0") }
    ui.pointer(:move, surface: 1, x: 112, y: 4, button: :left)
    ui.pointer(:release, surface: 1, x: 112, y: 4)
    assert_equal [17.0, 17.0], shapes("transition").filter_map { |s| s["damping"] }
  end

  def test_gradient
    ui = open_demo("gradient")
    assert_equal 12, shapes("gradient").size
    assert_equal 1, shapes("gradient_polygon").size
    before = shapes("gradient")
    ui.press("Oklab")
    assert ui.text?("sRGB")
    refute_equal before, shapes("gradient")
  end

  def test_opacity
    ui = open_demo("opacity")
    assert ui.text?("opacity: 1.0")
    ui.pointer(:press, x: 5, y: 5)
    assert ui.text?("opacity: 0.0")
  end

  def test_painting
    ui = open_demo("painting")
    base = shapes("polyline").size
    ui.pointer(:press, x: 20, y: 10)
    ui.pointer(:move, x: 80, y: 15, shift: true, button: :left)
    assert_equal base + 1, shapes("polyline").size
    assert_equal [[20,10],[80,10]], shapes("polyline").last.fetch("points")
    ui.pointer(:move, x: 83, y: 23, button: :left)
    assert_equal [83,23], shapes("polyline").last.fetch("points").last
    ui.pointer(:release, x: 83, y: 23)
    ui.press("Clear")
    assert_equal base, shapes("polyline").size
    ui.press("Grid")
    assert_operator shapes("polyline").size, :>, base + 100
    ui.press("Scribble")
    assert_equal base + 30, shapes("polyline").size
    ui.press("Dashed")
    assert ui.text?("Solid")
    assert_equal [4, 2], shapes("polyline").last.fetch("dash")
    assert shapes("path").any? { |p| p["commands"].any? { |c| c["op"] == "arc_to" } }
    assert shapes("path").any? { |p| p["commands"].any? { |c| c["op"] == "curve_to" } }
  end

  def test_painting_cancels_when_left_button_is_lost
    ui = open_demo("painting")
    base = shapes("polyline").size
    ui.pointer(:press, x: 10, y: 5, button: :right)
    ui.pointer(:move, x: 20, y: 10, button: :right)
    ui.pointer(:release, x: 20, y: 10, button: :right)
    assert_equal base, shapes("polyline").size
    ui.pointer(:press, x: 10, y: 5)
    ui.pointer(:move, x: 22, y: 10)
    ui.pointer(:move, x: 25, y: 8, button: :left)
    ui.pointer(:release, x: 25, y: 8)
    assert_equal base, shapes("polyline").size
  end

  def test_damping_cancels_when_left_button_is_lost
    ui = open_demo("animation")
    ui.pointer(:press, surface: 1, x: 112, y: 4)
    ui.pointer(:move, surface: 1, x: 224, y: 4)
    ui.pointer(:move, surface: 1, x: 10, y: 4, button: :left)
    ui.pointer(:press, surface: 1, x: 10, y: 4, button: :right)
    assert_equal [17.0, 17.0], shapes("transition").filter_map { |s| s["damping"] }
  end

  def test_paths_bench
    ui = open_demo("paths_bench")
    paths = shapes("path")
    assert_equal 2000, paths.length
    assert_equal ["oklab", 0.7], paths.first.fetch("gradient").values_at("space", "start")
    assert_equal "close", paths.last.fetch("commands").last.fetch("op")
    ui.press("Pause")
    assert ui.text?("Resume")
  end

  def test_pattern
    ui = open_demo("pattern")
    assert ui.text?("Elements the same height should align")
    assert_equal 8, shapes("pattern").length
    assert_equal 1, shapes("gradient").length
  end

  def test_shadow
    ui = open_demo("shadow")
    assert ui.text?("Drop + Inset")
    assert_operator shapes("shadow").count { |s| s["inset"] }, :>=, 6
  end

  def test_svg_animation
    ui = open_demo("svg_animation")
    initial = shapes("sprite")
    assert_equal 100, initial.count { |s| s["motion"] == "rotate" && s["period_ms"] == 2000 }
    assert_equal 100, initial.count { |s| s["motion"] == "pulse" && s["period_ms"] == 1750 }
    assert initial.all? { |s| s["mode"] == "retained" }
    ui.press("Mode: retained scene")
    assert ui.text?("Mode: re-render")
    assert_equal ["rerender"], shapes("sprite").map { |s| s["mode"] }.uniq
  end
end
