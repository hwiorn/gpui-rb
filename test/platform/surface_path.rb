# frozen_string_literal: true
# allium:GPUI/NativePath
require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class SurfacePathPlatformTest < Minitest::Test
  def render(ui)
    outline = GPUI::Path.new do |p|
      p.move_to(5, 35)
      p.curve_to(40, 35, 20, 5)
      p.cubic_bezier_to(65, 35, 45, 15, 60, 15)
      p.arc_to(95, 55, rx: 30, ry: 20)
      p.close
    end
    ui.canvas(width: 180, height: 100) do |pen|
      pen.gradient_path(outline, from: "#265fa8", to: "#ffffff", space: :oklab, opacity: 0.8, from_opacity: 0.5)
      pen.path(outline, stroke: "#202124", width: 2, dash: [4, 2])
      pen.polyline([[5, 70], [15, 70], [36, 77], [100, 77]], color: "#265fa8", dash: [6, 2], opacity: 0.75)
    end
  end

  def test_closed_path_and_continuous_dash_reach_the_scene
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) { |frames| scenes.concat(JSON.parse(test_draw_windows(frames, false))) }
    GPUI.run { |ui| render(ui) }
    assert_equal 3, scenes.fetch(0).fetch("paths")
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_dashes_and_arcs_change_the_painted_outline
    line = [[5, 70], [15, 70], [36, 77], [100, 77]]
    solid = outline { |pen| pen.polyline(line, color: "#265fa8") }
    assert_equal solid, outline { |pen| pen.polyline(line, color: "#265fa8") }
    refute_equal solid, outline { |pen| pen.polyline(line, color: "#265fa8", dash: [6, 2]) }
    bends = [->(p) { p.line_to(90, 50) }, ->(p) { p.arc_to(90, 50, rx: 40, ry: 40) },
             ->(p) { p.arc_to(90, 50, rx: 40, ry: 40, sweep: false) }].map do |bend|
      shape = GPUI::Path.new { |p| p.move_to(10, 50); bend.call(p) }
      outline { |pen| pen.path(shape, stroke: "#202124", width: 2) }
    end
    assert_equal 3, bends.uniq.size
  end

  def outline(&shapes)
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) { |frames| scenes.concat(JSON.parse(test_draw_labels(frames))) }
    GPUI.run { |ui| ui.canvas(width: 180, height: 100, &shapes) }
    scenes.fetch(0).fetch("outlines").tap { |found| assert_equal 1, found.size }
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_invalid_radius_commands_and_dashes_rejected_by_native_bridge
    original = GPUI::Session.new { |ui| render(ui) }.snapshot
    GPUI.send(:native_validate, original)
    [
      ->(shapes) { shapes[0][:commands][3][:rx] = 0 },
      ->(shapes) { shapes[0][:commands].shift },
      ->(shapes) { shapes[0][:commands][1][:cx] = 16_777_217 },
      ->(shapes) { shapes[1][:dash] = [0] },
      ->(shapes) { shapes[1][:width] = 0 },
      ->(shapes) { shapes[2][:dash] = [] }
    ].each do |mutate|
      frame = JSON.parse(original, symbolize_names: true)
      mutate.call(frame.dig(:children, 0, :shapes))
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  end
end
