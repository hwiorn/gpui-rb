# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "gpui/testing"

# allium:GPUI/PointerOwnership
class ReleaseOutTest < Minitest::Test
  def setup
    @events = []
    @keys = [:a, :b]
    @generation = 0
    @driver = GPUI::Testing::Driver.new do |ui|
      generation = @generation
      @keys.each do |key|
        ui.interactive(focus_key: key,
                       on_press: ->(_) { @generation += 1 },
                       on_release: ->(e) { @events << [key, generation, e] },
                       on_release_out: ->(e) { @events << [key, generation, e] }) { |box| box.text(key.to_s) }
      end
    end
  end

  def teardown
    @driver&.close
  end

  def test_release_is_owned_per_button_and_redraw_uses_current_callback
    @driver.pointer(:release_out, x: -2, y: 0)
    @driver.pointer(:press, x: 1, y: 2).pointer(:press, x: 2, y: 2, button: :right, surface: 1)
    @driver.pointer(:release_out, x: -2, y: 0, surface: 1)
    @driver.pointer(:release_out, x: -2, y: 0, button: :right)
    assert_empty @events
    @keys.reverse!
    @driver.refresh.pointer(:release_out, x: -4, y: 7, shift: true, surface: 1)
    @driver.pointer(:release_out, x: -4, y: 7, surface: 1)
    @driver.pointer(:release_out, x: 40, y: -1, button: :right)
    assert_equal [:a, :b], @events.map(&:first)
    assert_equal 2, @events.first[1]
    assert_equal GPUI::PointerEvent.new(:release_out, -4.0, 7.0, 0.0, 0.0, :left, true, false, false, false, 1),
                 @events.first.last
    assert_equal :right, @events.last.last.button
  end

  def test_a_mounted_explicit_key_can_switch_release_handlers
    [[:a, :a, [:after]], [:a, :b, []], [nil, nil, []]].each do |before, after, expected|
      pressed = GPUI.state(false)
      seen = []
      app = GPUI::Testing::Driver.new do |ui|
        release = if pressed.value
                    ->(_) { seen << :after }
                  else
                    ->(_) { seen << :before }
                  end
        ui.interactive(focus_key: pressed.value ? after : before, on_press: ->(_) { pressed.value = true },
                       on_release_out: release) { |area| area.text("Drag") }
      end
      app.pointer(:press, x: 3, y: 2).refresh.pointer(:release_out, x: -5, y: 2)
      app.pointer(:release_out, x: -5, y: 2)
      assert_equal expected, seen
    ensure
      app&.close
    end
  end

  def test_duplicate_release_owner_keys_are_rejected
    error = assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        2.times { ui.interactive(focus_key: :drag, on_release_out: ->(_) {}) { |area| area.text("Drag") } }
      end.snapshot
    end
    assert_match(/duplicate .*focus key/, error.message)
  end

  def test_release_inside_and_remount_cancel_ownership
    @driver.pointer(:press, x: 1, y: 1).pointer(:release, x: 2, y: 2)
    @driver.pointer(:release_out, x: -1, y: 0)
    assert_equal [:release], @events.map { |event| event.last.kind }
    @driver.pointer(:press, x: 1, y: 1)
    @keys.shift
    @driver.refresh.pointer(:release_out, x: -1, y: 0)
    @keys.unshift(:a)
    @driver.refresh.pointer(:release_out, x: -1, y: 0)
    assert_equal 1, @events.length
  end

  def test_release_out_alone_tracks_implicit_press_and_inside_cleanup
    app = GPUI::Testing::Driver.new do |ui|
      ui.interactive(on_release_out: ->(event) { @events << event }) { |area| area.text("Area") }
    end
    app.pointer(:press, x: 1, y: 1).pointer(:release, x: 1, y: 1).pointer(:release_out, x: -1, y: 0)
    assert_empty @events
    app.pointer(:press, x: 1, y: 1).refresh.pointer(:release_out, x: -1, y: 0)
    assert_equal [:release_out], @events.map(&:kind)
    assert_raises(ArgumentError) { app.pointer(:press, x: -1, y: 1) }
  ensure
    app&.close
  end

  def test_painting_finishes_without_reentry
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/painting.rb", __dir__))
    app.pointer(:press, x: 3, y: 1).pointer(:move, x: 12, y: 14, button: :left)
    assert app.text?("2 points")
    app.pointer(:release_out, x: -10, y: 9)
    refute app.text?("2 points")
    app.pointer(:move, x: 20, y: 17, button: :left)
    refute app.text?("3 points")
  ensure
    app&.close
  end
end
