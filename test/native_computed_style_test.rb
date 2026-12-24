# frozen_string_literal: true
# allium:GPUI/ScopeStyle

require "minitest/autorun"
require "gpui"

class NativeComputedStyleTest < Minitest::Test
  def details
    { "background" => +"#abcdef", "opacity" => 0.6, "visible" => true, "hovered" => false, "active" => false,
      "padding_x" => 6.0, "padding_y" => 4.0, "font" => +"Demo", "text_align" => "right", "border" => "#123456",
      "line_clamp" => 2, "overflow" => "hidden", "width" => 80.0, "decoration" => "underline" }
  end

  def test_actual_ruby_locations_follow_each_phase
    seen = []
    layout = ->(style) { seen << style; [80, 20] }
    prepare = ->(frame) { seen << frame.style; frame.source_location }
    paint = ->(_pen, frame, value) { seen << frame.style; assert_equal prepare.source_location.take(2), value }
    control = GPUI::Interactivity.new(request_layout: layout, prepaint: prepare, &paint)
    session = GPUI::Session.new { |ui| ui.custom_element(key: :card, interactivity: control) }
    node = JSON.parse(session.snapshot)["children"].first
    token = node.values_at("hook", "generation")
    session.custom_layout(*token, details)
    session.custom_prepaint(*token, [0, 0, 80, 20], details)
    session.custom_paint(*token, [0, 0, 80, 20], details.merge("hovered" => true))
    assert_equal %i[layout prepaint paint], seen.map(&:phase)
    assert_equal [layout, prepare, paint].map { |p| p.source_location.take(2) }, seen.map(&:source_location)
    assert_equal control.source_location, seen.last.source_location
    assert_equal control.source_location(:layout), seen.first.source_location
    assert_predicate seen.last.source_location.first, :frozen?
    assert seen.last.hovered
    refute seen.first.hovered
  ensure
    session&.close
  end

  def test_computed_values_are_owned_and_typed
    data = details
    style = GPUI::ComputedStyle.from(data)
    data["background"].clear
    data["font"].clear
    assert_equal "#abcdef", style.background
    assert_equal "Demo", style.font
    assert_predicate style.font, :frozen?
    assert_equal [:right, :hidden, :underline], [style.text_align, style.overflow, style.decoration]
    assert_equal [6, 4, 80, 2], [style.padding_x, style.padding_y, style.width, style.line_clamp]
    assert_nil style.height
    assert_raises(ArgumentError) { GPUI::ComputedStyle.from(details.merge("border" => "red")) }
    assert_raises(ArgumentError) { GPUI::ComputedStyle.from(details.merge("text_align" => "middle")) }
    assert_raises(ArgumentError) { GPUI::ComputedStyle.from(details.merge("padding_x" => Float::NAN)) }
  end

  def test_phase_query_rejects_unknown_names_and_does_not_impute_missing_callbacks
    custom = GPUI::Interactivity.new {}
    assert_nil custom.source_location(:prepaint)
    assert_nil custom.source_location(:layout)
    assert_raises(ArgumentError) { custom.source_location(:before) }
  end
end
