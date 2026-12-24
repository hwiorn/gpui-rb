# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ChartViewportTest < Minitest::Test
  # allium:GPUI/ChartViewport
  def test_history_stays_fixed_live_follows_and_cursor_clamps
    view = GPUI::ChartViewport.new(count: 200)
    assert_equal 140...200, view.range
    assert_equal 59, view.cursor
    view.count = 201
    assert_equal 141...201, view.range
    view.pan(-10)
    view.count = 210
    assert_equal 131...191, view.range
    refute view.live?
    view.zoom(30)
    assert_equal 161...191, view.range
    assert_equal 29, view.cursor
    view.seek(0)
    view.zoom(60)
    assert_equal 30, view.cursor
    view.pan(-500)
    assert_equal 0...60, view.range
    view.live!
    assert_equal 150...210, view.range
    assert_equal 59, view.cursor
    assert view.live?
    view.zoom(1)
    assert_equal 15, view.length
    view.zoom(5000)
    assert_equal 120, view.length
    view.count = 4
    assert_equal 0...4, view.range
    assert_equal 3, view.cursor
  end

  # allium:GPUI/ChartViewport
  def test_invalid_boundaries_and_tracking
    assert_raises(ArgumentError) { GPUI::ChartViewport.new(count: 0) }
    assert_raises(ArgumentError) { GPUI::ChartViewport.new(count: 60, max_length: 14) }
    view = GPUI::ChartViewport.new(count: 65)
    assert_raises(TypeError) { view.pan(1.5) }
    assert_raises(ArgumentError) { view.zoom(0) }
    assert_raises(IndexError) { view.seek(60) }
    latest = GPUI.computed { view.range.end }
    view.pan(-3)
    assert_equal 62, latest.value
    view.pan(100)
    assert_equal 65, latest.value
  end

  # allium:GPUI/ChartApp
  def test_session_zoom_history_preserves_live_orders
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/market.rb", __dir__))
    assert app.text?("Live · 60 bars")
    app.pointer(:wheel, x: 170, y: 80, delta_y: 1)
    assert app.text?("Live · 30 bars")
    app.key(:key_down, "left")
    assert app.text?("History · 30 bars")
    assert_includes app.texts.join(" "), "T-35"
    app.press("Step")
    assert_includes app.texts.join(" "), "T-35"
    app.press("Buy")
    assert_includes app.texts.join(" "), "T1     SIM00000     BUY 10"
    app.press("Live")
    assert app.text?("Live · 30 bars")
    assert_includes app.texts.join(" "), "T-28"
    assert app.text?("Position 10")
    assert app.pointer(:wheel, x: 36, y: 0, delta_y: -1).text?("Live · 60 bars")
  ensure
    app&.close
  end
end
