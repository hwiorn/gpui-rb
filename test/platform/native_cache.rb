# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"
require "tempfile"

# allium:GPUI/ElementMedia
class NativeCachePlatformTest < Minitest::Test
  PNG = File.expand_path("../../examples/gpui/media/ridge-00.png", __dir__)
  OTHER = File.expand_path("../../examples/gpui/media/ridge-01.png", __dir__)

  def draw(store, capacity: 3, keys: nil, &block)
    frames = []
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) do |snapshots|
      keys ? test_keys(snapshots, keys) : test_draw_windows(snapshots, true)
    end
    GPUI.run do |ui|
      snapshot = store.snapshot
      frames << snapshot if snapshot
      ui.image_cache(:gallery, store:, capacity:, &block)
    end
    refute_empty frames
    frames.last
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_real_load_and_automatic_descendant_requests
    store = GPUI::ImageStore.new
    store.load(PNG)
    observed = draw(store) { |gallery| gallery.image(OTHER) }
    assert_equal 2, observed.length
    refute observed.empty?
    assert_equal :ready, observed.entries.fetch(PNG).status
    assert_equal :ready, observed.entries.fetch(OTHER).status
    assert_nil store.snapshot
  end

  def test_capacity_remove_and_clear_use_native_entries
    store = GPUI::ImageStore.new
    store.load(PNG)
    store.load(OTHER)
    assert_equal [OTHER], draw(store, capacity: 1) { |g| g.text("Album") }.entries.keys
    store.load(PNG)
    store.load(OTHER)
    remaining = draw(store, keys: %w[tab enter tab tab]) { |g| g.button("Remove") { store.remove(PNG) } }
    assert_equal [OTHER], remaining.entries.keys
    store.load(OTHER)
    empty = draw(store, keys: %w[tab enter tab tab]) { |g| g.button("Clear") { store.clear } }
    assert empty.empty?
    assert_equal 0, empty.length
  end

  def test_decode_failure_is_not_reported_as_a_success
    Tempfile.create(["broken", ".png"]) do |file|
      file.binmode
      file.write("\x89PNG\r\n\x1A\n".b)
      file.flush
      store = GPUI::ImageStore.new
      item = store.load(file.path)
      observed = draw(store) { |g| g.text("Album") }
      bad = observed.entries.fetch(item.path)
      assert_equal :failed, bad.status
      refute_empty bad.error
    end
  end

  def test_global_asset_probe_is_test_only_and_distinct_from_the_scoped_cache
    original = GPUI.method(:native_run)
    probes = []
    GPUI.define_singleton_method(:native_run) { |frames| probes << test_image_asset(frames, PNG) }
    GPUI.run { |ui| ui.image(PNG) }
    GPUI.run { |ui| ui.image_cache(:photos) { |g| g.image(PNG) } }
    assert_equal [[true, false], [false, false]], probes
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_invalid_native_cache_commands_are_rejected
    store = GPUI::ImageStore.new
    store.load(PNG)
    session = GPUI::Session.new { |ui| ui.image_cache(:files, store:) { |g| g.text("Album") } }
    frame = session.snapshot
    GPUI.send(:native_validate, frame)
    [{ op: "other" }, { path: "relative.png" }, { path: "https://example.invalid/a.png" },
     { path: "\0" }, { revision: 0 }, { revision: 2 }, { op: "clear" }].each do |change|
      data = JSON.parse(frame)
      data.dig("children", 0, "store", "commands", 0).merge!(change.transform_keys(&:to_s))
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(data)) }
    end
  ensure
    session&.close
  end
end
