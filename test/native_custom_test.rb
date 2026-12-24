# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class NativeCustomTest < Minitest::Test
  COMPUTED = { "background" => "#abcdef", "opacity" => 0.75, "visible" => true,
               "hovered" => false, "active" => false }.freeze

  def session_for(painter)
    session = GPUI::Session.new do |ui|
      ui.custom_element(key: :example, interactivity: painter, style: GPUI.style(hover: "#123456"))
    end
    [session, JSON.parse(session.snapshot).fetch("children").first]
  end

  # allium:GPUI/MotionLayout
  def test_owned_layout_prepaint_and_paint_follow_the_registered_generation
    order = []
    size = [120.5, 40]
    input = GPUI::Interactivity.new(
      request_layout: ->(style) { order << [:size, style.background, style.visible]; size },
      prepaint: ->(frame) { order << [:prepaint, frame.bounds.x]; frame.bounds.width / 2 }
    ) do |pen, frame, width|
      order << [:paint, frame.style.opacity, frame.style.hovered, width]
      pen.rect(0, 0, width, frame.bounds.height, fill: "#355577")
    end
    assert_equal __FILE__, input.source_location.first
    assert input.source_location.frozen?
    session, node = session_for(input)
    assert_equal "custom_element", node.fetch("kind")
    assert_empty order
    slot = node.fetch("hook")
    frame = node.fetch("generation")
    bounds = [10, 5, 110.5, 40]
    assert_equal size, session.custom_layout(slot, frame, COMPUTED)
    assert_raises(KeyError) { session.custom_paint(slot, frame, bounds, COMPUTED) }
    assert session.custom_prepaint(slot, frame, bounds, COMPUTED)
    drawing = JSON.parse(session.custom_paint(slot, frame, bounds, COMPUTED))
    assert_equal 110.5, drawing.fetch("width")
    assert_equal [[:size, "#abcdef", true], [:prepaint, 10.0], [:paint, 0.75, false, 55.25]], order
    assert_raises(KeyError) { session.custom_paint(slot, frame, bounds, COMPUTED) }
    session.snapshot
    assert_nil session.custom_layout(slot, frame, COMPUTED)
    assert_nil session.custom_prepaint(slot, frame, bounds, COMPUTED)
    assert_nil session.custom_paint(slot, frame, bounds, COMPUTED)
    assert_equal 3, order.size
  ensure
    session&.close
  end

  def test_invalid_or_ambiguous_controls_are_rejected_before_native_code
    assert_raises(ArgumentError) { GPUI::Interactivity.new }
    assert_raises(TypeError) { GPUI::Interactivity.new(prepaint: true) {} }
    assert_raises(TypeError) { GPUI::Interactivity.new(request_layout: "a") {} }
    assert_raises(TypeError) { session_for(:invalid) }
    control = GPUI::Interactivity.new {}
    assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        2.times { ui.custom_element(key: "same", interactivity: control) }
      end.snapshot
    end
    [[], false, [3], [0, 2], [-1, 2], [2, 65_536], [1.0, Float::INFINITY], [2, Float::NAN]].each do |bad|
      control = GPUI::Interactivity.new(request_layout: ->(_) { bad }) {}
      session, node = session_for(control)
      assert_raises(ArgumentError) { session.custom_layout(node["hook"], node["generation"], COMPUTED) }
      session.close
    end
  end

  def test_layer_observer_can_publish_measurements_but_computed_layout_cannot
    observed = GPUI.state(0)
    session = GPUI::Session.new do |ui|
      ui.div(on_children_prepainted: ->(items) { observed.value = items.first.width.to_i }) do |row|
        row.text(observed.value.to_s)
      end
    end
    node = JSON.parse(session.snapshot).fetch("children").first
    key = node.values_at("hook", "generation")
    session.start
    assert session.layer_bounds(*key, [[0, 0, 36, 20]])
    assert_equal 36, observed.value
    assert_includes session.poll, "36"
    assert_nil session.layer_bounds(*key, [[0, 0, 12, 20]])
    assert_equal 36, observed.value
    control = GPUI::Interactivity.new(request_layout: ->(_) { observed.value = 4 }) {}
    leaf, wire = session_for(control)
    error = assert_raises(RuntimeError) { leaf.custom_layout(wire["hook"], wire["generation"], COMPUTED) }
    assert_match(/computed blocks/, error.message)
    assert_equal 36, observed.value
  ensure
    session&.close
    leaf&.close
  end

  def test_a_reusable_definition_does_not_share_prepaint_values
    control = GPUI::Interactivity.new(prepaint: ->(f) { f.bounds.x }) do |pen, frame, offset|
      raise "aliased" unless offset == frame.bounds.x

      pen.rect(1, 1, 3, 3, fill: "#234567")
    end
    session = GPUI::Session.new do |ui|
      %i[west east].each { |key| ui.custom_element(key:, interactivity: control) }
    end
    nodes = JSON.parse(session.snapshot).fetch("children")
    assert_equal 2, nodes.map { |node| node["id"] }.uniq.size
    slots = nodes.map { |n| [n.fetch("hook"), n.fetch("generation"), [n["id"] + 1, 3, 12, 23], COMPUTED] }
    slots.each { |args| assert session.custom_prepaint(*args) }
    slots.reverse_each { |args| assert session.custom_paint(*args) }
  ensure
    session&.close
  end
end
