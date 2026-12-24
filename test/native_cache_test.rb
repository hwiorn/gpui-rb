# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

# allium:GPUI/ElementMedia
class NativeCacheTest < Minitest::Test
  PNG = File.expand_path("../examples/gpui/media/ridge-00.png", __dir__)
  OTHER = File.expand_path("../examples/gpui/media/ridge-01.png", __dir__)

  def setup
    @store = GPUI::ImageStore.new
  end

  def teardown
    @session&.close
  end

  def mount
    @session = GPUI::Session.new do |ui|
      ui.image_cache(:photos, store: @store, capacity: 2) { |images| images.text("Photos") }
    end
    tracking = wire
    @session.start
    tracking
  end

  def wire
    JSON.parse(@session.snapshot).dig("children", 0, "store")
  end

  # Only a wire fixture. Real cache counts are checked by the in-memory driver.
  def publish(tracking, entries, count: entries.length, empty: entries.empty?)
    @session.image_store_snapshot(tracking.fetch("owner"), tracking.fetch("revision"),
                                  JSON.generate(count:, empty:, entries:))
  end

  def test_no_synthetic_hits_before_native_layout_and_no_public_global_probe
    item = @store.load(PNG)
    assert_instance_of GPUI::ImageCacheItem, item
    assert_equal PNG, item.path
    assert_nil item.get
    assert_nil item.use_image
    assert_nil @store.snapshot
    assert_nil @store.length
    assert_nil @store.empty?
    assert_nil @store[PNG]
    refute_respond_to @store, :asset_cached?
    tracking = mount
    assert_equal [{ "op" => "load", "path" => PNG, "revision" => 1 }], tracking.fetch("commands")
    assert_nil @store[PNG]
    assert_nil @store.length
  end

  def test_immutable_entry_transitions_and_distinct_failed_result
    item = GPUI::ImageCacheItem.new(@store, PNG)
    tracking = mount
    publish(tracking, [{ path: PNG, status: "loading" }])
    assert_equal 1, @store.length
    refute @store.empty?
    assert_equal :loading, item.get.status
    assert_same @store[PNG], item.use_image
    assert_nil @store[OTHER]
    assert_predicate item.get, :frozen?
    assert_predicate item.get.path, :frozen?
    assert_predicate @store.snapshot.entries, :frozen?
    assert_empty wire.fetch("commands")
    publish(tracking, [{ path: PNG, status: "ready" }])
    assert_equal :ready, item.get.status
    assert_nil item.get.error
    publish(tracking, [{ path: PNG, status: "failed", error: "Invalid PNG" }])
    assert_equal :failed, item.get.status
    assert_equal "Invalid PNG", item.get.error
    assert_predicate item.get.error, :frozen?
    @store.remove(PNG)
    assert_equal :failed, item.get.status
    publish(wire, [])
    assert_nil item.get
    assert @store.empty?
    assert_equal 0, @store.length
  end

  def test_commands_are_ordered_and_only_acknowledged_by_current_mount
    @store.load(PNG)
    first = mount
    @store.load(OTHER)
    @store.remove(PNG)
    @store.remove_asset(OTHER)
    @store.clear
    latest = wire
    assert_equal %w[load load remove remove_asset clear], latest.fetch("commands").map { |c| c.fetch("op") }
    assert_equal [1, 2, 3, 4, 5], latest.fetch("commands").map { |c| c.fetch("revision") }
    assert_nil publish(first, [{ path: PNG, status: "ready" }])
    assert_nil @store.snapshot
    publish(latest, [])
    @store.load(PNG)
    assert_equal [{ "op" => "load", "path" => PNG, "revision" => 6 }], wire.fetch("commands")
  end

  def test_reactive_use_image_updates_the_render_but_get_is_a_read_only_peek
    item = @store.load(PNG)
    @session = GPUI::Session.new do |ui|
      ui.image_cache(:photos, store: @store) { |images| images.text(item.use_image&.status.to_s) }
    end
    first = wire
    @session.start
    result = publish(first, [{ path: PNG, status: "ready" }])
    assert_equal "ready", JSON.parse(result).dig("patch", 0, 1, "child", "children", 0, "content")
    assert_nil publish(first, [{ path: PNG, status: "ready" }])
    @session.close
    assert_nil item.get

    @session = GPUI::Session.new do |ui|
      ui.image_cache(:photos, store: @store) { |images| images.text(item.get&.status.to_s) }
    end
    second = wire
    @session.start
    assert_nil publish(second, [{ path: PNG, status: "loading" }])
    assert_equal :loading, item.get.status
  end

  def test_ownership_scope_replacement_and_stale_reports
    generation = 0
    render = lambda do |ui|
      ui.image_cache(:photos, store: @store, generation:) { |images| images.text("Gallery") }
    end
    @session = GPUI::Session.new(&render)
    first = wire
    @session.start
    other = GPUI::Session.new(&render)
    assert_raises(ArgumentError) do
      other.snapshot
      other.start
    end
    other.close
    publish(first, [{ path: PNG, status: "ready" }])
    generation += 1
    replacement = wire
    refute_equal first.fetch("owner"), replacement.fetch("owner")
    assert_nil @store.snapshot
    assert_nil publish(first, [{ path: PNG, status: "ready" }])
    assert_nil @store.snapshot
    publish(replacement, [])
    @session.close
    assert_nil @store.snapshot
    later = GPUI::Testing::Driver.new(&render)
    assert_includes later.snapshot, '"store"'
  ensure
    later&.close
    other&.close
  end

  def test_invalid_bindings_paths_and_queue_limits
    assert_raises(TypeError) { @store.dup }
    assert_raises(TypeError) { GPUI::ImageCacheItem.new(:bad, PNG) }
    assert_raises(TypeError) { GPUI.build { |ui| ui.image_cache(:cat, store: :bad) {} } }
    assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        ui.image_cache(:first, store: @store) {}
        ui.image_cache(:second, store: @store) {}
      end.snapshot
    end
    assert_raises(TypeError) { @store.load(:bad) }
    assert_raises(ArgumentError) { @store.load("missing.png") }
    assert_raises(ArgumentError) { @store.load(__FILE__) }
    ["", "bad\0name", "https://example.invalid/logo.png", "a" * 4097, "\xFF".b].each do |path|
      assert_raises(ArgumentError) { @store.remove(path) }
    end
    128.times { @store.clear }
    assert_raises(RangeError) { @store.clear }
    assert_equal 128, mount.fetch("commands").length
  end

  def test_reject_invalid_or_inconsistent_native_observations
    first = mount
    ready = { path: PNG, status: "ready" }
    assert_raises(ArgumentError) { publish(first, [ready], empty: true) }
    assert_raises(ArgumentError) { publish(first, [ready], count: 2) }
    assert_raises(ArgumentError) { publish(first, [ready, ready]) }
    assert_raises(ArgumentError) { publish(first, [ready.merge(status: "missing")]) }
    assert_raises(ArgumentError) { publish(first, [ready.merge(status: "failed")]) }
    assert_raises(ArgumentError) { publish(first, [ready.merge(path: "relative.png")]) }
    assert_nil @store.snapshot
  end

  def test_example_uses_native_commands_without_reporting_headless_cache_hits
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/native_cache.rb", __dir__))
    assert app.text?("Waiting for the native cache")
    app.press("Preload")
    assert_includes app.snapshot, '"op":"load"'
    app.press("Remove first")
    assert_includes app.snapshot, '"op":"remove"'
    app.press("Clear")
    assert_includes app.snapshot, '"op":"clear"'
    assert app.text?("Waiting for the native cache")
  ensure
    app&.close
  end
end
