# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeCustomPlatformTest < Minitest::Test
  def with_driver
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_draw_windows(frames, false) }
    yield
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_real_gpui_layout_and_computed_paint
    log = []
    instrument = GPUI::Interactivity.new(
      request_layout: ->(s) { log << [:request, s.background, s.visible]; [95.5, 27.5] },
      prepaint: ->(f) { log << [:prepaint, f.bounds.width, f.style.opacity]; :ready }
    ) do |pen, frame, prepared|
      log << [:paint, frame.bounds.height, frame.style.background, prepared, frame.style.hovered]
      pen.rect(1, 1, 4, 4, fill: "#356688")
    end
    style = GPUI.style(background: "#285695", opacity: 0.75, hover: "#d36f37")
    with_driver do
      GPUI.run { |ui| ui.custom_element(key: :meter, interactivity: instrument, style:) }
    end
    assert_equal [:request, :prepaint, :paint], log.first(3).map(&:first)
    assert_equal ["#285695", true], log[0].drop(1)
    assert_in_delta 95.5, log[1][1], 0.51
    assert_in_delta 0.75, log[1][2], 0.01
    assert_in_delta 27.5, log[2][1], 0.51
    # The in-memory pointer starts over the first element.
    assert_equal true, log[2][4]
    assert_equal "#d36f37", log[2][2]
    assert_equal :ready, log[2][3]
  end

  def test_callback_errors_leave_the_native_loop_as_the_original_exception
    failure = StandardError.new("layout failed")
    [:layout, :prepaint, :paint].each do |phase|
      painter = GPUI::Interactivity.new(
        request_layout: ->(_) { raise failure if phase == :layout; [80, 30] },
        prepaint: ->(_) { raise failure if phase == :prepaint }
      ) { raise failure if phase == :paint }
      error = assert_raises(StandardError) do
        with_driver { GPUI.run { |ui| ui.custom_element(key: :broken, interactivity: painter) } }
      end
      assert_same failure, error
    end
  end
end
