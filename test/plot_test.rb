require "minitest/autorun"
require "gpui"

class PlotTest < Minitest::Test
  def test_scaled_lines_and_flat_series
    line, flat = GPUI.build do |ui|
      ui.line_plot([-Float::MAX, 0, Float::MAX], width: 104, height: 54)
      ui.line_plot([7, 7], width: 104, height: 54)
    end.children
    assert_equal [[2.0, 52.0], [52.0, 27.0], [102.0, 2.0]], line.shapes.last.fetch(:points)
    assert_equal [[2.0, 27.0], [102.0, 27.0]], flat.shapes.last.fetch(:points)
  end

  def test_up_down_flat_and_volume
    chart = GPUI.build do |ui|
      ui.candlestick_plot([[1, 3, 0, 2], [2, 2, 0, 1], [1, 1, 1, 1]], width: 64, height: 104,
                          up: "#00ff00", down: "#ff0000", volume: [10, 5, 0])
    end.children.first
    rects = chart.shapes.select { |shape| shape[:kind] == :rect }
    assert_equal 5, rects.size
    assert_equal [0x00ff00, 0xff0000], rects.map { |r| r[:color] }.uniq
    rects.each do |rect|
      assert_operator rect[:height], :>, 0
      assert_operator rect[:y] + rect[:height], :<=, chart.height
    end
  end

  def test_cursor_tracks_the_plotted_sample
    line, bars = GPUI.build do |ui|
      ui.line_plot([10, 20, 30], width: 104, height: 54, cursor: 1)
      ui.candlestick_plot([[10, 30, 10, 20]], width: 104, height: 54, cursor: 0, cursor_color: "#afbacc")
    end.children
    assert_equal [52, 27], line.shapes.first(2).map.with_index { |s, i| s[i.zero? ? :x : :y] }
    assert_equal 0xafbacc, bars.shapes.last[:color]
    assert_equal 27, bars.shapes.last[:y]
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.line_plot([1, 2], width: 80, height: 30, cursor: -1) } }
  end

  def test_bad_series
    GPUI.build do |ui|
      [[], [1], [1, Float::NAN], [0, Float::INFINITY], [0] * 4097].each do |values|
        assert_raises(ArgumentError) { ui.line_plot(values, width: 100, height: 50) }
      end
      [[], [[1, 2, 3]], [[3, 2, 1, 0]], [[1, 2, 1, Float::NAN]]].each do |bars|
        assert_raises(ArgumentError) { ui.candlestick_plot(bars, width: 100, height: 50) }
      end
      assert_raises(ArgumentError) { ui.candlestick_plot([[1, 2, 1, 2]], width: 100, height: 50, volume: [-2]) }
      assert_raises(ArgumentError) { ui.line_plot([1, 2], width: 0, height: 10) }
    end
  end
end
