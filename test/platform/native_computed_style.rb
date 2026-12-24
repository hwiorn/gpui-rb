# frozen_string_literal: true
# allium:GPUI/ScopeStyle

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeComputedStylePlatformTest < Minitest::Test
  def test_resolved_insets_default_border_and_clamp_in_real_phases
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_draw_windows(frames, false) }
    observations = []
    layout = ->(style) { observations << style; [120, 40] }
    prepare = ->(frame) { observations << frame.style; frame.bounds }
    paint = lambda do |pen, frame, bounds|
      observations << frame.style
      assert_in_delta 120, bounds.width, 0.51
      assert_equal frame.source_location, frame.style.source_location
      pen.rect(1, 1, 4, 4, fill: frame.style.color)
    end
    control = GPUI::Interactivity.new(request_layout: layout, prepaint: prepare, &paint)
    style = GPUI.style(width: 88, padding: 3, padding_x: 7, border: "#336699", radius: 5,
                       line_clamp: 2, text_align: :right, color: "#112233", decoration: :underline)
    GPUI.run { |ui| ui.custom_element(key: :card, interactivity: control, style:) }
    assert_equal %i[layout prepaint paint], observations.first(3).map(&:phase)
    assert_equal 88, observations.first.width
    observations.each do |s|
      assert_equal control.source_location(s.phase), s.source_location
      assert_equal [7, 3], [s.padding_x, s.padding_y]
      assert_equal ["#336699", 1, 5], [s.border, s.border_width, s.radius]
      assert_equal [2, :hidden], [s.line_clamp, s.overflow]
      assert_equal ["#112233", :right, :underline], [s.color, s.text_align, s.decoration]
      assert_operator s.font_size, :>, 0
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
