# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "tmpdir"

class ImageAndFontDetailsTest < Minitest::Test
  PNM = "P6 1 1 255\n\xFF\x00\x00".b
  SAMPLES = { ".pnm" => PNM, ".tiff" => "II*\0rest".b, ".tif" => "MM\0*rest".b, ".ico" => "\0\0\1\0rest".b }.freeze

  def teardown = @app&.shutdown

  # allium:GPUI/ImageFormats
  def test_more_image_formats_are_accepted
    SAMPLES.each_value do |bytes|
      assert_equal bytes, GPUI.send(:encoded_image, bytes)
      GPUI::Drawing.new(5, 5).image(0, 0, 5, 5, bytes)
    end
    ["P8 1 1\n", "P6x", "II*", "\0\0\2\0rest"].each { |bytes| assert_raises(ArgumentError, bytes.inspect) { GPUI.send(:encoded_image, bytes.b) } }
  end

  # allium:GPUI/ImageFormats
  def test_more_image_files_are_accepted
    Dir.mktmpdir do |dir|
      SAMPLES.each do |extension, bytes|
        path = File.join(dir, "a#{extension}")
        File.binwrite(path, bytes)
        assert_equal path, GPUI::Session.new { |ui| ui.image(path) }.then { |session| JSON.parse(session.snapshot).dig("children", 0, "path") }
      end
      path = File.join(dir, "wrong.ico")
      File.binwrite(path, PNM)
      assert_raises(ArgumentError) { GPUI::Session.new { |ui| ui.image(path) }.snapshot }
    end
  end

  # allium:GPUI/ObliqueText
  # allium:GPUI/WarmFonts
  def test_requests_are_encoded
    assert_equal :oblique, GPUI.style(italic: :oblique).italic
    assert_raises(ArgumentError) { GPUI.style(italic: :slanted) }
    sent = queued do
      GPUI.desktop.font_metrics("Noto", size: 16, italic: :oblique) { |_| }
      GPUI.desktop.measure_text("a", size: 16, italic: :oblique) { |_| }
      GPUI.desktop.warm_fonts("Noto", "Lilex", weight: :bold)
      assert_raises(ArgumentError) { GPUI.desktop.warm_fonts }
      assert_raises(ArgumentError) { GPUI.desktop.warm_fonts(*["a"] * 65) }
      assert_raises(TypeError) { GPUI.desktop.measure_text("a", size: 16, italic: :slanted) { |_| } }
    end
    assert_equal %w[oblique oblique], sent.first(2).map { |request| request["italic"] }
    assert_equal({ "kind" => "warm_fonts", "families" => %w[Noto Lilex], "weight" => "bold", "italic" => false }, sent.last)
  end

  # allium:GPUI/GlyphBox
  def test_metrics_can_lack_a_glyph_box
    metrics = GPUI::FontMetrics.new(family: "Noto", size: 16, ascent: 12.5, descent: 3.5, cap_height: 11.0, x_height: 8.0,
                                    em_width: 16.0, digit_width: 9.0, units_per_em: 1000)
    assert_nil metrics.glyph_box
  end

  private

  def queued(&commands)
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    @app.effects.map { |_, json| JSON.parse(json).except("ticket") }
  end
end
