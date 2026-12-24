# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

class ImageCacheTest < Minitest::Test
  def test_key_and_generation
    revision = GPUI.state(0)
    session = GPUI::Session.new do |ui|
      ui.image_cache(:cover, generation: revision.value) do |cache|
        cache.button("Refresh") { revision.value += 1 }
      end
    end
    initial = JSON.parse(session.snapshot)["children"].first
    assert_equal "image_cache", initial["kind"]
    assert_equal "cover", initial["key"]
    assert_equal 0, initial["generation"]
    same = JSON.parse(session.snapshot)["children"].first
    assert_equal initial, same
    id = initial.dig("child", "children", 0, "id")
    after = JSON.parse(session.snapshot(id))["children"].first
    assert_equal initial["key"], after["key"]
    assert_equal 1, after["generation"]
  ensure
    session&.close
  end

  def test_invalid_scope
    [nil, "", "bad\0key", "a" * 129, 12].each do |key|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.image_cache(key) {} } }
    end
    [-1, 0.5, 2**64].each do |value|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.image_cache(:cover, generation: value) {} } }
    end
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.image_cache(:cover) } }
    assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        ui.image_cache(:cover) {}
        ui.image_cache("cover") {}
      end.snapshot
    end
  end
end
