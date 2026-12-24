# frozen_string_literal: true
# allium:GPUI/MotionLayout
require "minitest/autorun"
require "gpui"

class NativeLayersTest < Minitest::Test
  def child(session)
    JSON.parse(session.snapshot).fetch("children").first
  end

  def test_edges
    edges = [2, 4.5, 6, 8]
    layer = child(GPUI::Session.new do |ui|
      ui.deferred(priority: 99) do |d|
        d.anchored(fit: :snap, margin: edges) { |a| a.text("edge") }
        edges.clear
      end
    end)
    assert_equal 99, layer["priority"]
    assert_equal [2, 4.5, 6, 8], layer.dig("child", "margin")
    [[1, 2], [1, 0, 0, -1], [0, 0, Float::NAN, 1]].each do |margin|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.anchored(fit: :snap, margin:) { |a| a.text("bad") } } }
    end
  end

  def test_fractional_query
    session = GPUI::Session.new do |ui|
      ui.container_query(fractional: true) { |box, w, h| box.text("#{w}:#{h}") }
    end
    frame = child(session)
    assert frame["fractional"]
    content = session.container_content(frame["id"], frame["generation"], 12.25, 0.75)
    assert_equal "12.25:0.75", JSON.parse(content)["content"]
    whole = session.container_content(frame["id"], frame["generation"], 12, 8)
    assert_equal "12.0:8.0", JSON.parse(whole)["content"]
    assert_raises(ArgumentError) { session.container_content(frame["id"], frame["generation"], Float::NAN, 1) }
  end

  def test_dynamic_children
    order = [1, 0]
    measured = []
    session = GPUI::Session.new do |ui|
      ui.div(prepaint_order: ->(count) { order.take(count) }, image_cache: :tiles,
             on_children_prepainted: ->(boxes) { measured << boxes }) do |div|
        div.text("first")
        div.text("second")
      end
    end
    frame = child(session)
    assert_equal "tiles", frame["image_cache"]
    key = frame.values_at("hook", "generation")
    assert_equal [1, 0], session.layer_order(*key)
    order.replace([0, 1])
    assert_equal [0, 1], session.layer_order(*key)
    order.replace([1, 1])
    assert_raises(ArgumentError) { session.layer_order(*key) }
    session.layer_bounds(*key, [[1,2,3,4], [6,7,8.5,9]])
    assert_predicate measured.first, :frozen?
    assert_equal 8.5, measured.first.last.width
    session.snapshot
    assert_nil session.layer_order(*key)
  end

  def test_canvas_passes_prepaint_value_once
    log = []
    token = Object.new
    session = GPUI::Session.new do |ui|
      ui.measured_canvas(style: GPUI.style(width: 180), prepaint: ->(b) { log << b; token }) do |pen, bounds, data|
        assert_same token, data
        pen.rect(0, 0, bounds.width, bounds.height, fill: "#265fa8")
      end
    end
    frame = child(session)
    assert_empty log
    assert_equal 180, frame.dig("style", "width")
    key = frame.values_at("hook", "generation")
    box = [10, 20, 10.5, 15]
    session.canvas_prepaint(*key, box)
    assert_equal 10, log.first.x
    assert_equal 10.5, JSON.parse(session.canvas_paint(*key, box)).dig("shapes", 0, "width")
    assert_raises(KeyError) { session.canvas_paint(*key, box) }
    session.snapshot
    assert_nil session.canvas_prepaint(*key, box)
  end
end
