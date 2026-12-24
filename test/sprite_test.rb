# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class SpriteTest < Minitest::Test
  MARK = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="5"/></svg>'

  def test_reuse_and_modes
    source = MARK.dup
    asset = GPUI::SpriteAsset.new(source)
    source.clear
    session = GPUI::Session.new do |ui|
      ui.sprite(asset, motion: :rotate, period_ms: 2000, color: "#3b82f6", max_fps: 30)
      ui.sprite(asset, motion: :pulse, period_ms: 1750, size: 16, color: "#16a34a", mode: :rerender)
    end
    first, second = JSON.parse(session.snapshot)["children"]
    assert_equal MARK, first["source"]
    assert_predicate asset.source, :frozen?
    assert_equal [1, "rotate", "retained", 2000, 24, 0x3b82f6, 30], first.values_at("id", "motion", "mode", "period_ms", "size", "color", "max_fps")
    assert_equal [2, "pulse", "rerender", 1750, 16], second.values_at("id", "motion", "mode", "period_ms", "size")
    assert_equal [], JSON.parse(session.update(nil)).fetch("patch")
  end

  def test_source_guards
    ["<image href='file:///tmp/image'/>", "<path fill='url(test)'/>", "<script/>"].each do |entry|
      assert_raises(ArgumentError) { GPUI::SpriteAsset.new("<svg viewBox='0 0 24 24'>#{entry}</svg>") }
    end
    assert_raises(ArgumentError) { GPUI::SpriteAsset.new(MARK + " " * 262_144) }
  end

  def test_boundaries
    asset = GPUI::SpriteAsset.new(MARK)
    GPUI.build do |ui|
      [{motion: :flash}, {mode: :fake}, {size: 0}, {period_ms: 0}, {max_fps: 241}, {color: "#123"}].each do |params|
        assert_raises(ArgumentError) { ui.sprite(asset, motion: :rotate, period_ms: 20, color: "#ffffff", **params) }
      end
      assert_raises(TypeError) { ui.sprite(MARK, motion: :rotate, period_ms: 20, color: "#ffffff") }
    end
  end
end
