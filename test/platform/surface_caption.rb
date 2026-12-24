# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class SurfaceCaptionPlatformTest < Minitest::Test
  def draw(overflow, align)
    paint do |pen|
      pen.text(0, 0, "ABCDEFGHIJKL", width: 36, align:, overflow:, color: "#123456", opacity: 0.5)
      pen.text(124, 0, "Next", width: 85, align: :right, color: "#224466")
      pen.gradient(0, 30, 120, 12, from: "#123456", to: "#789abc", from_opacity: 0, to_opacity: 0.8, opacity: 0.6)
      pen.line(2, 50, 120, 50, color: "#123456", opacity: 0.5)
    end
  end

  def paint(&shapes)
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) { |frames| scenes.replace(JSON.parse(test_draw_labels(frames))) }
    GPUI.run { |ui| ui.canvas(width: 320, height: 72, &shapes) }
    scenes.fetch(0)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/NativeCaption
  def test_clipped_label_right_alignment_and_ellipsis
    visible = draw(:visible, :left)
    clipped = draw(:clip, :right)
    shorter = draw(:ellipsis, :center)
    assert_operator clipped.fetch("paths"), :>, 0
    # Every scene also holds the four glyphs of "Next".
    glyphs = [visible, clipped, shorter].map { |scene| scene.fetch("mask_sprites") - 4 }
    assert_equal 12, glyphs.first
    glyphs.drop(1).each { |count| assert_includes 1...12, count }
  end

  # allium:GPUI/NativeCaption
  def test_width_never_cuts_glyphs_vertically
    %i[clip ellipsis].each do |overflow|
      labels = draw(overflow, :left).fetch("glyphs")
      refute_empty labels
      labels.each do |glyph|
        _, top, _, height = glyph.fetch("box")
        _, clip_top, _, clip_height = glyph.fetch("clip")
        assert_operator top, :>=, clip_top
        assert_operator top + height, :<=, clip_top + clip_height, overflow
      end
    end
    widths = %i[visible clip].map { |mode| draw(mode, :left).fetch("glyphs").map { |g| g.fetch("clip")[2] }.min }
    assert_operator widths.last, :<, widths.first
  end

  # allium:GPUI/NativeCaption
  def test_alignment_and_opacity_reach_painted_glyphs
    left, center, right = %i[left center right].map do |align|
      glyphs = paint { |pen| pen.text(10, 0, "AB", width: 100, align:, color: "#123456", opacity: 0.5) }.fetch("glyphs")
      assert_equal [0.5], glyphs.map { |glyph| glyph.fetch("alpha").round(3) }.uniq
      glyphs.map { |glyph| glyph.fetch("box").first }.min
    end
    assert_operator left, :<, center
    assert_in_delta (left + right) / 2, center, 1
  end

  # allium:GPUI/NativeCaption
  def test_invalid_opacity_and_forged_width
    session = GPUI::Session.new do |ui|
      ui.canvas(width: 64, height: 24) { |pen| pen.text(0, 0, "X", width: 16, color: "#121212") }
    end
    frame = JSON.parse(session.snapshot)
    GPUI.native_validate(JSON.generate(frame))
    label = frame.fetch("children").first.fetch("shapes").first
    { "opacity" => 1.1, "width" => 0, "align" => "bogus", "overflow" => "bad" }.each do |key, value|
      original = label[key]
      label[key] = value
      assert_raises(ArgumentError) { GPUI.native_validate(JSON.generate(frame)) }
      label[key] = original
      label.delete(key) if original.nil?
    end
  ensure
    session&.close
  end
end
