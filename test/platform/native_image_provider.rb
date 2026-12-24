# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

# allium:GPUI/ScopeCache
class NativeImageProviderPlatformTest < Minitest::Test
  PNG = File.expand_path("../../examples/gpui/media/ridge-00.png", __dir__)
  SECOND = File.expand_path("../../examples/gpui/media/ridge-01.png", __dir__)

  def draw(keys: nil, &block)
    result = nil
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) do |frames|
      result = keys ? test_keys(frames, keys) : JSON.parse(test_draw_windows(frames, true))
    end
    GPUI.run(&block)
    result
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_late_provider_reports_without_a_parent_mount
    asset = GPUI::ImageAsset.new(File.binread(PNG))
    %i[query list motion].product([false, true]).each do |kind, preload|
      provider = GPUI::ImageProvider.new { asset }
      item = provider.load(:icon) if preload
      samples = []
      body = proc { |child, *| child.image(:icon, cache: provider, style: GPUI.style(width: 60, height: 50)) }
      scene = draw do |ui|
        samples << (preload ? item.use_image : provider.store[asset])&.status
        raise "provider remount loop" if samples.size > 8

        case kind
        when :query then ui.container_query(width: 200, height: 90, &body)
        when :list then ui.uniform_list(count: 1, height: 90, row_height: 60, &body)
        when :motion
          timing = GPUI::Animation.new(duration_ms: 60_000, easing: ->(_) { 0.5 })
          ui.with_animation(key: "icon", animation: timing, render_frame: ->(frame) { frame.content(&body) })
        end
      end
      assert_operator scene.first.fetch("color_sprites"), :>, 0
      assert_equal [nil, :ready], samples, "#{kind} preload=#{preload}"
      assert_nil provider.store.snapshot
    end
  end

  def test_shared_provider_observes_div_scope_and_explicit_image_as_one_cache
    provider = GPUI::ImageProvider.new(capacity: 3) { |key| key == :cover ? PNG : SECOND }
    observations = []
    draw do |ui|
      current = provider.store.snapshot
      observations << current if current
      ui.image_cache(provider) { |scope| scope.image(PNG) }
      ui.div(image_cache: provider) { |div| div.image(SECOND) }
      ui.image(:cover, cache: provider)
    end
    refute_empty observations
    assert_equal [PNG, SECOND].sort, observations.last.entries.keys.sort
    assert_equal [:ready], observations.last.entries.values.map(&:status).uniq
  end

  def test_load_get_and_use_image_own_the_first_frame_after_the_origin_window_closes
    provider = GPUI::ImageProvider.new { |name| name == :cover ? PNG : GPUI::ImageAsset.new(File.binread(PNG)) }
    file = provider.load(:cover)
    bytes = provider.load(:embedded)
    observed = []
    draw do |ui|
      ui.div(image_cache: provider) { |panel| panel.text("Ready") }
      observed << [file.get, file.use_image, bytes.use_image]
    end
    peek, watch, embedded = observed.last
    refute_nil peek
    assert_same peek, watch
    assert_nil file.get
    pixels = watch.pixels
    assert_instance_of GPUI::CachePixels, pixels
    assert_equal File.binread(PNG, 8, 16).unpack("N2"), [pixels.width, pixels.height]
    assert_equal pixels.width * pixels.height * 4, pixels.bgra.bytesize
    assert_equal pixels, embedded.pixels
    assert_predicate pixels.bgra, :frozen?
    scene = draw { |ui| ui.cached_image(pixels, style: GPUI.style(width: 80, height: 60)) }
    assert_operator scene.first.fetch("color_sprites"), :>, 0
  end

  def test_asset_removal_invalidates_other_bound_providers_and_keeps_owned_pixels
    first = GPUI::ImageProvider.new { PNG }
    second = GPUI::ImageProvider.new { PNG }
    retained = second.load(:photo)
    first.load(:photo)
    snapshots = []
    draw(keys: %w[tab enter tab tab tab]) do |ui|
      ui.button("Evict") { first.store.remove_asset(PNG) }
      ui.image_cache(first) { |scope| scope.text("Primary") }
      ui.div(image_cache: second) { |scope| scope.text("Detail") }
      snapshots << [first.store.length, second.store.length, retained.use_image]
    end
    assert snapshots.any? { |a, b, _| a == 1 && b == 1 }
    assert_equal [0, 0, nil], snapshots.last
  end

  def test_provider_tracks_live_memory_and_registry_images_without_an_explicit_load
    asset = GPUI::ImageAsset.new(File.binread(PNG))
    provider = GPUI::ImageProvider.new(capacity: 2) { |name| name == "converted" ? SECOND : asset }
    registry = GPUI::ImageRegistry.new.register("png") { |path| File.binread(path) }
    converted = GPUI::ImageAsset.new(File.binread(SECOND))
    observed = []
    scene = draw do |ui|
      observed << provider.store.snapshot
      tile = GPUI.style(width: 48, height: 40)
      ui.image(:embedded, cache: provider, style: tile)
      ui.image_bytes(asset.bytes, cache: provider, style: tile)
      ui.image("converted", cache: provider, registry:, style: tile)
    end
    assert_operator scene.first.fetch("color_sprites"), :>=, 3
    assert_equal [asset.key, converted.key].sort, observed.last.entries.keys.sort
    assert_equal [:ready], observed.last.entries.values.map(&:status).uniq
    assert_nil provider.store.snapshot
  end

  def test_rendered_memory_is_evictable_and_can_be_reloaded_after_invalidation
    asset = GPUI::ImageAsset.new(File.binread(PNG))
    provider = GPUI::ImageProvider.new { asset }
    observed = []
    visible = GPUI.state(true)
    draw(keys: %w[tab enter tab tab tab]) do |ui|
      ui.button("Evict") { visible.value = false; provider.remove("logo") }
      ui.div(image_cache: provider) do |panel|
        panel.image("logo", cache: provider) if visible.value
      end
      observed << provider.store[asset]&.status
    end
    assert_includes observed, :ready
    assert_nil observed.last

    observed.clear
    draw(keys: %w[tab enter tab tab tab]) do |ui|
      ui.button("Reopen") { provider.invalidate }
      ui.image("logo", cache: provider)
      observed << [provider.generation, provider.store[asset]&.status]
    end
    assert_includes observed, [0, :ready]
    assert_equal [1, :ready], observed.last
  end

  def test_preloaded_animated_memory_asset_retains_the_first_frame_for_readback
    bytes = File.binread(File.join(File.dirname(PNG), "daylight.gif"))
    provider = GPUI::ImageProvider.new { GPUI::ImageAsset.new(bytes) }
    item = provider.load(:animation)
    observed = []
    scene = draw do |ui|
      ui.image(:animation, cache: provider, style: GPUI.style(width: 96, height: 60))
      observed << item.use_image
    end
    assert_operator scene.first.fetch("color_sprites"), :>, 0
    pixels = observed.last.pixels
    assert_equal bytes.unpack("@6v2"), [pixels.width, pixels.height]
    assert_equal pixels.width * pixels.height * 4, pixels.bgra.bytesize
  end

  def test_provider_missing_and_decode_failure_do_not_report_a_false_hit
    corrupt = GPUI::ImageAsset.new("\x89PNG\r\n\x1A\ntruncated".b)
    provider = GPUI::ImageProvider.new { |name| name == :missing ? "#{PNG}.absent" : corrupt }
    observed = []
    draw do |ui|
      ui.image(:missing, cache: provider, fallback: "Missing file")
      ui.image(:corrupt, cache: provider, fallback: "Unreadable data")
      observed << provider.store.snapshot
    end
    assert_equal [corrupt.key], observed.last.entries.keys
    entry = observed.last.entries.fetch(corrupt.key)
    assert_equal :failed, entry.status
    refute_empty entry.error
    assert_nil entry.pixels
  end

  def test_native_memory_keys_cannot_be_replaced_by_file_paths_or_detached_from_provider
    provider = GPUI::ImageProvider.new
    session = GPUI::Session.new { |ui| ui.image_bytes(File.binread(PNG), cache: provider) }
    frame = session.snapshot
    GPUI.send(:native_validate, frame)
    [{ "asset_key" => nil }, { "asset_key" => PNG }, { "asset_key" => "memory:xyz" },
     { "provider" => nil }, { "cache" => "extra" }, { "bytes" => "bad!" },
     { "path" => PNG, "bytes" => nil }].each do |changes|
      data = JSON.parse(frame)
      data.dig("children", 0).merge!(changes)
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(data)) }
    end
  ensure
    session&.close
  end

  def test_native_rejects_inconsistent_pixel_payloads_and_provider_limits
    session = GPUI::Session.new do |ui|
      ui.cached_image(GPUI::CachePixels.new(width: 1, height: 1, bgra: "\0\0\0\xff".b))
      ui.div(image_cache: GPUI::ImageProvider.new)
    end
    frame = session.snapshot
    GPUI.send(:native_validate, frame)
    [[:width, 0], [:height, 2], [:bgra, "zzzzzzzz"]].each do |key, value|
      data = JSON.parse(frame)
      data.dig("children", 0)[key.to_s] = value
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(data)) }
    end
    data = JSON.parse(frame)
    data.dig("children", 1, "provider")["capacity"] = 0
    assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(data)) }
  ensure
    session&.close
  end
end
