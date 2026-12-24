# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class LayersTest < Minitest::Test
  def test_eight_anchor_points_and_two_position_modes
    corners = %i[top_left top_center top_right left_center right_center bottom_left bottom_center bottom_right]
    app = GPUI::Testing::Driver.new do |ui|
      corners.each_with_index do |anchor, i|
        ui.anchored(x: i, y: -3.5, anchor:, position_mode: i.even? ? :local : :window) do |child|
          child.text(anchor.to_s)
        end
      end
    end

    layers = JSON.parse(app.snapshot).fetch("children")
    assert_equal corners.map(&:to_s), layers.map { |node| node.fetch("anchor") }
    assert_equal %w[local window] * 4, layers.map { |node| node.fetch("position_mode") }
    assert_equal [7, -3.5], layers.last.fetch("position")
    assert_equal "switch", layers.last.fetch("fit")
    assert_equal [0, 0], layers.last.fetch("offset")
    assert_nil layers.last["outside"]
  ensure
    app&.close
  end

  def test_attached_popup_copies_coordinates_and_flips_with_its_target
    target = [30, 12, 110, 35]
    offset = [4, -0.5]
    layer = GPUI.build do |ui|
      ui.anchored(attach: target, corner: :top_right, offset:, fit: :snap, margin: 6) { |p| p.text("Actions") }
    end.children.fetch(0)
    target.clear
    offset[0] = 50
    assert_equal [30, 12, 110, 35], layer.attach
    assert_equal [4, -0.5], layer.offset
    assert_predicate layer.attach, :frozen?
    assert_predicate layer.offset, :frozen?
    assert_equal :top_right, layer.corner
    assert_equal :snap, layer.fit
    assert_equal 6, layer.margin
    assert_nil layer.position
  end

  def test_nested_layers_keep_real_button_callbacks_and_retire_outside_click_tokens
    open = GPUI.state(true)
    count = GPUI.state(0)
    session = GPUI::Session.new do |ui|
      if open.value
        ui.deferred(priority: 1) do |d|
          d.anchored(on_mouse_down_out: -> { open.value = false }) do |panel|
            panel.deferred(priority: 2) do |nested|
              nested.button("Action") { count.value += 1 }
            end
          end
        end
      end
      ui.text("Count: #{count.value}")
    end
    first = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "deferred", first.fetch("kind")
    assert_equal 1, first.fetch("priority")
    popup = first.fetch("child")
    assert_equal "anchored", popup.fetch("kind")
    id = popup.fetch("outside")
    assert_equal 2, popup.fetch("child").fetch("priority")
    clicked = JSON.parse(session.snapshot(popup.dig("child", "child", "id")))
    assert_equal 1, count.value
    current = clicked.dig("children", 0, "child", "outside")
    refute_equal id, current
    assert_nil session.layer_out(id)
    assert open.value
    closed = JSON.parse(session.layer_out(current))
    refute open.value
    assert_equal "Count: 1", closed.dig("replace", "children", 0, "content")
    assert_nil session.layer_out(current)
  ensure
    session&.close
  end

  def test_button_in_a_deferred_anchor_is_visible_to_the_driver
    active = GPUI.state(true)
    app = GPUI::Testing::Driver.new do |ui|
      if active.value
        ui.deferred { |d| d.anchored { |a| a.button("Dismiss") { active.value = false } } }
      else
        ui.text("Closed")
      end
    end
    assert app.press("Dismiss").text?("Closed")
    assert_raises(ArgumentError) { app.press("Dismiss") }
  ensure
    app&.close
  end

  def test_invalid_placement_and_child_count_rejected_before_render
    [
      { x: 2 }, { y: 3 }, { x: Float::INFINITY, y: 4 }, { x: 0, y: Float::NAN },
      { offset: [1] }, { offset: [0, 16_777_217] }, { attach: [0, 0, 1, 0] },
      { attach: [1, 1, -1, 2] }, { attach: [1, 2, 3, 4], x: 0, y: 0 },
      { corner: :nowhere }, { anchor: :center }, { fit: :stretch }, { position_mode: :screen },
      { margin: 3 }, { fit: :snap, margin: -1 }, { fit: :snap, margin: 16_777_217 }
    ].each do |options|
      assert_raises(ArgumentError, options.inspect) do
        GPUI.build { |ui| ui.anchored(**options) { |a| a.text("Popup") } }
      end
    end
    [{ offset: {} }, { attach: false }, { x: "0", y: 0 }, { on_mouse_down_out: :close }].each do |options|
      assert_raises(TypeError) { GPUI.build { |ui| ui.anchored(**options) { |a| a.text("Popup") } } }
    end
    assert_raises(ArgumentError) { GPUI.build(&:anchored) }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.anchored { |_| nil } } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.deferred { |a| a.text("a"); a.text("b") } } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.deferred(priority: 1.5) { |a| a.text("Popup") } } }
    [-1, 65_536].each do |priority|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.deferred(priority:) { |a| a.text("Popup") } } }
    end
  end
end
