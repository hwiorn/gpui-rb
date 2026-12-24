# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class SurfaceDriverTest < Minitest::Test
  def teardown
    @driver&.close
  end

  # allium:GPUI/SurfaceDriver
  def test_pointer_uses_the_current_surface_order_and_rebuilds_the_display
    calls = []
    show = GPUI.state(true)
    label = GPUI.state("Ready")
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.interactive(on_press: ->(_) { show.value = false }) {} if show.value
      ui.row do |row|
        row.interactive(on_wheel: ->(e) { calls << e; label.value = "Scrolled" },
                        on_press: ->(e) { calls << e }, on_move: ->(e) { calls << e },
                        on_release: ->(e) { calls << e }) { |surface| surface.text(label.value) }
      end
    end

    assert_same @driver, @driver.pointer(:wheel, surface: 1, x: 4.5, y: 0, delta_x: -1, delta_y: 8.25, shift: true, control: true)
    assert @driver.text?("Scrolled")
    assert_equal [:wheel, 4.5, 0.0, -1.0, 8.25, nil, true, false, true, false, 0, false, :moved], calls.last.deconstruct
    assert_instance_of Float, calls.last.y
    @driver.pointer(:press, x: 0, y: 1)
    assert_raises(IndexError) { @driver.pointer(:wheel, surface: 1, x: 0, y: 10) }
    @driver.pointer(:press, x: 2, y: 4).pointer(:move, x: 5, y: 3, button: :left)
           .pointer(:release, x: 3, y: 5, button: :right)
    assert_equal [:wheel, :press, :move, :release], calls.map(&:kind)
    assert_equal [nil, :left, :left, :right], calls.map(&:button)
  end

  # allium:GPUI/SurfaceDriver
  def test_key_up_and_down_use_real_modifier_flags_and_repeat
    calls = []
    label = GPUI.state("Ready")
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.interactive(on_press: ->(_) { flunk }) {}
      ui.interactive(on_key_down: ->(e) { calls << e; label.value = e.key },
                     on_key_up: ->(e) { calls << e }) { |surface| surface.text(label.value) }
    end

    assert_same @driver, @driver.key(:key_down, "left", surface: 1, alt: true, platform: true, repeat: true)
    assert @driver.text?("left")
    @driver.key(:key_up, "left", surface: 1)
    assert_equal [:key_down, "left", false, true, false, true, true, nil, false], calls.first.deconstruct
    assert_equal [:key_up, "left", false, false, false, false, false, nil, false], calls.last.deconstruct
  end

  def test_unsupported_and_invalid_events_are_rejected_before_dispatch
    calls = []
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.interactive(on_key_down: ->(e) { calls << e }, on_press: ->(e) { calls << e },
                     on_wheel: ->(e) { calls << e }) {}
    end
    [-1, 1, "0", nil].each do |surface|
      assert_raises(IndexError) { @driver.key(:key_down, "a", surface:) }
      assert_raises(IndexError) { @driver.pointer(:press, surface:, x: 1, y: 1) }
    end
    assert_raises(ArgumentError) { @driver.key(:press, "a") }
    assert_raises(ArgumentError) { @driver.key(:key_up, "a") }
    assert_raises(ArgumentError) { @driver.key(:key_down, "b", alt: 1) }
    assert_raises(ArgumentError) { @driver.key(:key_down, "b", repeat: "true") }
    [:left, "", "tab", "a\0b", "\xFF", "\xFF".b, "z".encode(Encoding::UTF_16LE)].each do |key|
      assert_raises(ArgumentError) { @driver.key(:key_down, key) }
    end
    [:key_down, :release, "move"].each do |kind|
      assert_raises(ArgumentError) { @driver.pointer(kind, x: 0, y: 0) }
    end
    ["1", -1, Float::NAN, Float::INFINITY, 10**400].each do |x|
      assert_raises(ArgumentError) { @driver.pointer(:press, x:, y: 3) }
    end
    assert_raises(ArgumentError) { @driver.pointer(:wheel, x: 0, y: 0, delta_y: Float::INFINITY) }
    assert_raises(ArgumentError) { @driver.pointer(:wheel, x: 0, y: 0, button: :left) }
    assert_raises(ArgumentError) { @driver.pointer(:press, x: 0, y: 0, button: :extra) }
    assert_raises(ArgumentError) { @driver.pointer(:press, x: 0, y: 0, delta_y: 1) }
    assert_empty calls
    @driver.key(:key_down, "a")
    assert_equal 1, calls.size
    @driver.close
    assert_raises(IOError) { @driver.pointer(:press, x: 0, y: 0) }
    assert_raises(IOError) { @driver.key(:key_down, "b") }
  end

  def test_callback_errors_close_the_driver_and_propagate
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.interactive(on_key_down: ->(_) { raise "bad handler" }) {}
    end
    assert_equal "bad handler", assert_raises(RuntimeError) { @driver.key(:key_down, "a") }.message
    assert_predicate @driver, :closed?
  end
end
