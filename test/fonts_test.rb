# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class FontsTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  def queued(&commands)
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    @app.effects.map { |_, json| JSON.parse(json).except("ticket") }
  end

  def metrics
    GPUI::FontMetrics.new(family: "Noto", size: 16, ascent: 12.5, descent: 3.5, cap_height: 11.0, x_height: 8.0,
                          em_width: 16.0, digit_width: 9.0, units_per_em: 1000)
  end

  # allium:GPUI/LoadFont
  # allium:GPUI/FontNames
  # allium:GPUI/FontMetrics
  # allium:GPUI/MeasureText
  def test_requests_are_encoded
    sent = queued do
      GPUI.desktop.load_font("a.ttf", "b.ttf") { |_, _| }
      GPUI.desktop.font_names { |_| }
      GPUI.desktop.font_metrics("Noto", size: 16, weight: :bold, italic: true) { |_| }
      GPUI.desktop.measure_text("가나", size: 14) { |_| }
      GPUI.desktop.measure_text("x", size: 14, font: "Noto", weight: :light) { |_| }
    end
    assert_equal [
      { "kind" => "load_font", "paths" => [File.expand_path("a.ttf"), File.expand_path("b.ttf")] }, { "kind" => "font_names" },
      { "kind" => "font_metrics", "family" => "Noto", "size" => 16, "weight" => "bold", "italic" => true },
      { "kind" => "measure_text", "text" => "가나", "size" => 14, "family" => nil, "weight" => "normal", "italic" => false },
      { "kind" => "measure_text", "text" => "x", "size" => 14, "family" => "Noto", "weight" => "light", "italic" => false }
    ], sent
  end

  # allium:GPUI/MeasureText
  # allium:GPUI/FontMetrics
  def test_bad_requests_are_rejected_before_queueing
    sent = queued do
      desktop = GPUI.desktop
      assert_raises(ArgumentError) { desktop.measure_text("a\nb", size: 14) { |_| } }
      assert_raises(ArgumentError) { desktop.measure_text("a\rb", size: 14) { |_| } }
      assert_raises(ArgumentError) { desktop.measure_text("a", size: 0) { |_| } }
      assert_raises(ArgumentError) { desktop.measure_text("a", size: 14, weight: :heavy) { |_| } }
      assert_raises(TypeError) { desktop.measure_text("a", size: 14, italic: 1) { |_| } }
      assert_raises(ArgumentError) { desktop.font_metrics("", size: 14) { |_| } }
      assert_raises(ArgumentError) { desktop.font_metrics("Noto", size: 14) }
      assert_raises(ArgumentError) { desktop.load_font("a.ttf") }
      assert_raises(ArgumentError) { desktop.load_font { |_, _| } }
      assert_raises(ArgumentError) { desktop.font_names }
    end
    assert_empty sent
  end

  # allium:GPUI/LoadFont
  # allium:GPUI/LoadFontFailure
  def test_replies_are_typed
    seen = []
    @driver = GPUI::Testing::Driver.new(on_open: lambda {
      2.times { GPUI.desktop.load_font("a.ttf") { |families, error| seen << [families, error] } }
      GPUI.desktop.font_names { |names| seen << names }
      2.times { GPUI.desktop.font_metrics("Noto", size: 16) { |found| seen << found } }
      GPUI.desktop.measure_text("x", size: 14) { |size| seen << size }
    }) { |ui| ui.text("x") }
    size = GPUI::TextSize.new(width: 7.5, ascent: 10.0, descent: 3.0)
    @driver.reply(:load_font, ["Noto"]).reply(:load_font, "not a font").reply(:font_names, %w[Arial Noto])
           .reply(:font_metrics, metrics).reply(:font_metrics, nil).reply(:measure_text, size)
    assert_equal [[["Noto"], nil], [[], "not a font"], %w[Arial Noto], metrics, nil, size], seen
    assert_equal 13.0, size.height
  end
end
