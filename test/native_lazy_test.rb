# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeLazyTest < Minitest::Test
  PNG = File.expand_path("../examples/gpui/media/ridge-00.png", __dir__)
  GIF = File.expand_path("../examples/gpui/media/daylight.gif", __dir__)

  def teardown
    @session&.close
    @driver&.close
  end

  def test_repeated_driver_measurements_preserve_query_text_and_images
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.container_query do |box, width, _|
        box.row do |row|
          row.text("Width #{width}", id: "label")
          row.image(PNG, cache: :thumbnail)
          row.image(GIF)
        end
      end
    end
    samples = [200, 200, 180].map do |width|
      @driver.measure_container(width:, height: 96)
      assert @driver.text?("Width #{width}")
      row = JSON.parse(@driver.snapshot).dig("children", 0, "children", 0, "children")
      [row[0]["id"], row[1]["cache"], row[1]["id"], row[2]["id"]]
    end
    assert_equal 1, samples.uniq.size
    refute_includes samples.first, nil
  end

  def test_both_list_kinds_can_remeasure_plain_text_and_cached_images
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.list(count: 1) { |item, _| item.text("Row", id: "label") }
      ui.uniform_list(count: 1) { |item, _| item.image(PNG, cache: :preview) }
    end
    2.times do
      @driver.list_item(0).list_item(0, list: 1)
      assert @driver.text?("Row")
    end
    refute @driver.closed?
  end

  def test_row_keys_outlive_reordering_without_conflicting_with_siblings_or_root
    order = %w[a b]
    @session = GPUI::Session.new do |ui|
      ui.text("root", id: "label")
      ui.image(PNG, cache: :thumbnail)
      %i[list uniform_list].each do |kind|
        ui.public_send(kind, count: 2, focus_key: kind, item_key: ->(i) { order.fetch(i) }) do |item, i|
          item.row do |row|
            row.text(order.fetch(i), id: "label")
            row.image(PNG, cache: :thumbnail)
            row.image(GIF)
            row.image(GIF)
          end
        end
      end
    end
    capture = lambda do
      nodes = JSON.parse(@session.snapshot).fetch("children")
      ids = {}
      2.times do |list|
        rows = JSON.parse(@session.list_items(list, nodes[list + 2]["generation"], 0, 2))
        rows.each do |row|
          label, image, gif, second = row.fetch("children")
          ids[[list, label["content"]]] = [label["id"], image["cache"], image["id"], gif["id"], second["id"]]
        end
      end
      ids
    end
    before = capture.call
    assert_equal 4, before.size
    assert_equal 20, before.values.flatten.uniq.size
    refute_includes before.values.flatten, "label"
    refute_includes before.values.flatten, "thumbnail"
    order.reverse!
    assert_equal before, capture.call
  end

  def test_same_face_repeatedly_measured_has_stable_image_identity
    @session = GPUI::Session.new do |ui|
      ui.list(count: 1) do |item, _|
        face = lambda do |box|
          box.image(GIF)
          box.image(PNG, loading: "Loading")
        end
        item.button("Preview", appearance: face) {}
      end
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    samples = 3.times.map do
      face = JSON.parse(@session.list_items(0, gen, 0, 1)).first.fetch("appearance")
      face.fetch("children").map { |child| child.fetch("id") }
    end
    assert_equal 1, samples.uniq.size
    assert_equal 2, samples.first.uniq.size
  end

  def test_actual_duplicate_keys_still_fail_in_a_row_and_at_root
    [->(box) { box.text("caption", id: "label") }, ->(box) { box.image(PNG, cache: :preview) }].each do |visual|
      root = GPUI::Session.new { |ui| 2.times { visual.call(ui) } }
      assert_raises(ArgumentError) { root.snapshot }
      root.close
      @session = GPUI::Session.new do |ui|
        ui.uniform_list(count: 1) do |item, _|
          item.row do |row|
            visual.call(row)
            row.button("Also here", appearance: visual) {}
          end
        end
      end
      gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
      assert_raises(ArgumentError) { @session.list_items(0, gen, 0, 1) }
      assert_nil @session.instance_variable_get(:@lazy_visuals)
      @session.close
    end
  end

  def test_root_keys_can_take_names_previously_allocated_to_a_lazy_view
    caption, cache = "root", "preview"
    @session = GPUI::Session.new do |ui|
      ui.text("root", id: caption)
      ui.image(PNG, cache:)
      ui.container_query do |box, *_|
        box.row do |row|
          row.text("nested", id: "name")
          row.image(PNG, cache: "tile")
        end
      end
    end
    capture = lambda do
      gen = JSON.parse(@session.snapshot).dig("children", 2, "generation")
      text, image = JSON.parse(@session.container_content(0, gen, 120, 100)).fetch("children")
      [text.fetch("id"), image.fetch("cache")]
    end
    caption, cache = capture.call
    updated = capture.call
    refute_equal caption, updated.first
    refute_equal cache, updated.last
    assert_equal updated, capture.call
  end

  def test_eviction_releases_visual_keys_and_never_grows_root_registries
    @session = GPUI::Session.new do |ui|
      ui.text("root", id: "fixed")
      ui.image(PNG, cache: :fixed)
      ui.list(count: 100_000) do |row, i|
        row.column do |cell|
          cell.text(i.to_s, id: "label-#{i}")
          cell.image(PNG, cache: "thumb-#{i}")
          cell.image(GIF)
        end
      end
    end
    gen = JSON.parse(@session.snapshot).dig("children", 2, "generation")
    256.times { |i| @session.list_items(0, gen, i, i + 1) }
    assert_equal ["fixed"], @session.instance_variable_get(:@text_callbacks).keys
    assert_equal [[:image, "fixed"]], @session.instance_variable_get(:@image_cache_keys).keys
    assert_equal 1, @session.instance_variable_get(:@gif_id)
    view = @session.instance_variable_get(:@lists).first
    assert_operator view.instance_variable_get(:@focus).size, :<=, 3
    assert_operator view.instance_variable_get(:@previous_focus).size, :<=, 3
  end
end
