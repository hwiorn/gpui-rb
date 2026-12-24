# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

# allium:GPUI/ScopeCache
class NativeImageProviderTest < Minitest::Test
  PNG = File.expand_path("../examples/gpui/media/ridge-00.png", __dir__)

  def setup
    @store = GPUI::ImageStore.new
    @provider = GPUI::ImageProvider.new(store: @store, capacity: 4) do |name|
      case name
      when :cover then PNG
      when :embedded then GPUI::ImageAsset.new(File.binread(PNG))
      else raise KeyError, "missing art"
      end
    end
  end

  def teardown
    @session&.close
  end

  def test_callable_provider_resolves_frozen_local_and_owned_sources
    assert_equal PNG, @provider.resolve(:cover)
    assert_predicate @provider.resolve(:cover), :frozen?
    blob = @provider.resolve(:embedded)
    assert_instance_of GPUI::ImageAsset, blob
    assert_equal File.binread(PNG), blob.bytes
    assert_predicate blob.bytes, :frozen?
    assert_equal Encoding::BINARY, blob.bytes.encoding
    assert_raises(KeyError) { @provider.resolve(:missing) }
    assert_raises(ArgumentError) { @provider.resolve("https://example.invalid") }
    assert_raises(ArgumentError) { GPUI::ImageProvider.new { "https://example.invalid/photo" }.resolve(:photo) }
    assert_raises(TypeError) { GPUI::ImageProvider.new { :unknown }.resolve(:photo) }
    assert_raises(TypeError) { GPUI::ImageProvider.new(store: false) {} }
    assert_raises(ArgumentError) { GPUI::ImageProvider.new(capacity: 0) {} }
    assert_raises(ArgumentError) { GPUI::ImageAsset.new("") }
    assert_raises(ArgumentError) { GPUI::ImageAsset.new("x" * 4_194_305) }
  end

  def test_provider_scopes_share_one_owner_and_rebind_on_generation_change
    @provider.load(:cover)
    @session = GPUI::Session.new do |ui|
      ui.div(image_cache: @provider) { |panel| panel.image(PNG) }
      ui.image_cache(@provider) { |pictures| pictures.text("Collection") }
      ui.image_cache(@provider) { |pictures| pictures.text("Again") }
    end
    first, second, third = JSON.parse(@session.snapshot).fetch("children")
    @session.start
    assert_equal first.fetch("provider"), second.fetch("store")
    assert_equal second.fetch("store"), third.fetch("store")
    assert_equal 4, first.dig("provider", "capacity")
    assert_equal "load", first.dig("provider", "commands", 0, "op")
    @provider.invalidate
    next_frame = JSON.parse(@session.snapshot).fetch("children")
    refute_equal first.dig("provider", "owner"), next_frame.first.dig("provider", "owner")
    assert_nil @store.snapshot
  end

  def test_multiple_mounted_providers_cannot_steal_the_same_store
    other = GPUI::ImageProvider.new(store: @store) { PNG }
    @session = GPUI::Session.new do |ui|
      ui.image_cache(@provider) { |p| p.text("One") }
      ui.div(image_cache: other)
    end
    assert_raises(ArgumentError) { @session.snapshot }
  end

  def test_owned_bgra_is_immutable_and_can_be_reused_after_eviction
    item = @provider.load(:cover)
    @session = GPUI::Session.new { |ui| ui.image_cache(@provider) { |g| g.text("Photos") } }
    binding = JSON.parse(@session.snapshot).dig("children", 0, "store")
    @session.start
    pixels = { width: 2, height: 1, bgra: "0000ffff00ff00ff" }
    entry = { path: PNG, status: "ready", pixels: }
    report(binding, [entry])
    assert_same item.get, item.use_image
    owned = item.get.pixels
    assert_instance_of GPUI::CachePixels, owned
    assert_predicate owned, :frozen?
    assert_predicate owned.bgra, :frozen?
    assert_equal [2, 1, [0, 0, 255, 255, 0, 255, 0, 255]], [owned.width, owned.height, owned.bgra.bytes]
    @store.clear
    cleared = JSON.parse(@session.snapshot).dig("children", 0, "store")
    report(cleared, [])
    assert_nil item.get
    copy = GPUI::Testing::Driver.new { |ui| ui.cached_image(owned, style: GPUI.style(width: 32, height: 16)) }
    node = JSON.parse(copy.snapshot).fetch("children").first
    assert_equal ["cached_image", 2, 1, pixels[:bgra]], node.values_at("kind", "width", "height", "bgra")
    assert_equal 32, node.dig("style", "width")
  ensure
    copy&.close
  end

  def test_invalid_pixels_or_report_are_never_accepted
    assert_raises(TypeError) { GPUI.build { |ui| ui.cached_image(Object.new) } }
    assert_raises(ArgumentError) { GPUI::CachePixels.new(width: 1, height: 2, bgra: "tiny") }
    assert_raises(ArgumentError) { GPUI::CachePixels.new(width: 0, height: 1, bgra: "") }
    @provider.load(:cover)
    @session = GPUI::Session.new { |ui| ui.image_cache(@provider) { |g| g.text("Photos") } }
    binding = JSON.parse(@session.snapshot).dig("children", 0, "store")
    @session.start
    [{ width: 1, height: 1, bgra: "bad!" }, { width: 2, height: 1, bgra: "00000000" }].each do |pixels|
      assert_raises(ArgumentError) { report(binding, [{ path: PNG, status: "ready", pixels: }]) }
    end
    assert_nil @store.snapshot
  end

  def test_memory_load_and_eviction_are_identity_bound
    item = @provider.load(:embedded)
    @session = GPUI::Session.new { |ui| ui.image_cache(@provider) { |g| g.text("Photos") } }
    frame = JSON.parse(@session.snapshot).dig("children", 0, "store")
    @session.start
    command = frame.fetch("commands").first
    assert_equal "load_bytes", command.fetch("op")
    assert_equal File.binread(PNG).unpack1("H*"), command.fetch("bytes")
    assert_nil item.get
    @provider.remove(:embedded)
    final = JSON.parse(@session.snapshot).dig("children", 0, "store", "commands").last
    assert_equal "remove", final.fetch("op")
    assert_equal command.fetch("path"), final.fetch("path")
  end

  def test_rendered_names_bytes_and_assets_share_the_identity_of_explicit_loads
    asset = @provider.resolve(:embedded)
    requested = @provider.load(:embedded)
    @session = GPUI::Session.new do |ui|
      ui.image(:embedded, cache: @provider, fit: :cover)
      ui.image(asset, cache: @provider, grayscale: true)
      ui.image_bytes(asset.bytes, cache: @provider)
    end
    first, second, third = JSON.parse(@session.snapshot).fetch("children")
    @session.start
    assert_equal "cover", first.fetch("fit")
    assert second.fetch("grayscale")
    assert_equal asset.key, requested.path
    [first, second, third].each do |node|
      refute node.key?("cache")
      assert_equal requested.path, node.fetch("asset_key")
      assert_equal asset.bytes.unpack1("H*"), node.fetch("bytes")
      assert_equal first.fetch("provider"), node.fetch("provider")
    end
    mount = first.fetch("provider")
    report(mount, [{ path: asset.key, status: "ready" }])
    assert_same @store[asset], requested.use_image
    @provider.invalidate
    frame = JSON.parse(@session.snapshot).dig("children", 0, "provider")
    refute_equal mount.fetch("owner"), frame.fetch("owner")
    assert_nil @store[asset]
  end

  def test_string_names_resolve_once_including_registry_results
    calls = []
    provider = GPUI::ImageProvider.new do |name|
      calls << name
      name == "embedded" ? GPUI::ImageAsset.new(File.binread(PNG)) : PNG
    end
    registry = GPUI::ImageRegistry.new.register("png") { |path| File.binread(path) }
    item = provider.load("converted", registry:)
    @session = GPUI::Session.new do |ui|
      ui.image("cover", cache: provider)
      ui.image("embedded", cache: provider)
      ui.image("converted", registry:, cache: provider)
    end
    first, second, third = JSON.parse(@session.snapshot).fetch("children")
    @session.start
    assert_equal %w[converted cover embedded converted], calls
    assert_equal PNG, first.fetch("path")
    refute first.key?("asset_key")
    assert_equal item.path, second.fetch("asset_key")
    assert_equal item.path, third.fetch("asset_key")
    assert_equal first.fetch("provider"), third.fetch("provider")
    provider.remove("converted", registry:)
    last = JSON.parse(@session.snapshot).dig("children", 0, "provider", "commands").last
    assert_equal ["remove", item.path], last.values_at("op", "path")
  end

  def test_missing_provider_files_and_declined_registry_preserve_fallback_without_fabricating_an_entry
    provider = GPUI::ImageProvider.new { |name| name == :missing ? "#{PNG}.absent" : PNG }
    registry = GPUI::ImageRegistry.new.register("png") { nil }
    @session = GPUI::Session.new do |ui|
      ui.image(:missing, cache: provider, fallback: "Missing")
      ui.image("declined", cache: provider, registry:, fallback: "Unavailable")
    end
    missing, declined = JSON.parse(@session.snapshot).fetch("children")
    assert_equal missing.fetch("provider"), declined.fetch("provider")
    assert_empty missing.dig("provider", "commands")
    assert_equal %w[Missing Unavailable], [missing, declined].map { |node| node.fetch("fallback") }
    [missing, declined].each do |node|
      assert node.fetch("failed")
      refute node.key?("path")
      refute node.key?("asset_key")
    end
    assert_raises(ArgumentError) { provider.load(:missing) }
    assert_raises(ArgumentError) { provider.load("declined", registry:) }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.image(:missing, cache: provider) } }
    assert_raises(KeyError) { GPUI.build { |ui| ui.image(:missing, cache: @provider, fallback: "Missing") } }
  end

  def test_snapshot_memory_key_allows_removal_without_rerunning_a_dynamic_loader
    item = @provider.load(:embedded)
    @session = GPUI::Session.new { |ui| ui.div(image_cache: @provider) }
    binding = JSON.parse(@session.snapshot).dig("children", 0, "provider")
    @session.start
    report(binding, [{ path: item.path, status: "ready" }])
    assert_same item.get, @store[item.path]
    @store.remove(item.path)
    command = JSON.parse(@session.snapshot).dig("children", 0, "provider", "commands", 0)
    assert_equal ["remove", item.path], command.values_at("op", "path")
    assert_raises(ArgumentError) { @store.load(item.path) }
    assert_raises(ArgumentError) { @store.remove("memory:invalid") }
  end

  def test_encoded_data_and_file_asset_operations_cannot_be_confused
    asset = @provider.resolve(:embedded)
    assert_raises(TypeError) { @store.remove_asset(asset) }
    assert_raises(ArgumentError) { @store.remove_asset(asset.key) }
    assert_raises(TypeError) { GPUI.build { |ui| ui.image_bytes(asset.bytes, cache: :file_cache) } }
    assert_raises(TypeError) { @provider.load(:embedded, registry: false) }
    provider = GPUI::ImageProvider.new { raise "invalid names must not invoke user code" }
    %w[https://example.invalid/art.png data:abc file:/path memory:abc].each do |invalid|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.image(invalid, cache: provider, fallback: "No") } }
    end
  end

  def test_late_provider_survives_report_repaint_and_retires_when_viewport_leaves
    item = @provider.load(:embedded)
    visible = true
    @session = GPUI::Session.new do |ui|
      ui.text(item.use_image&.status.to_s.empty? ? "Wait" : "Ready")
      if visible
        ui.container_query { |panel, *_| panel.image(:embedded, cache: @provider) }
      end
    end
    generation = JSON.parse(@session.snapshot).dig("children", 1, "generation")
    @session.start
    first = JSON.parse(@session.container_content(0, generation, 80, 60)).fetch("provider")
    entries = [{ path: item.path, status: "ready" }]
    refute_nil report(first, entries)
    assert_equal :ready, item.get.status
    generation = JSON.parse(@session.snapshot).dig("children", 1, "generation")
    second = JSON.parse(@session.container_content(0, generation, 90, 60)).fetch("provider")
    assert_equal first.fetch("owner"), second.fetch("owner")
    assert_empty second.fetch("commands")
    assert_nil report(first, entries)
    visible = false
    @session.snapshot
    assert_nil item.get
    assert_nil report(first, entries)
    assert_nil @store.snapshot
  end

  def test_late_mount_transaction_releases_a_failed_or_empty_batch
    fail_batch = false
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 2) do |row, index|
        raise "broken row" if fail_batch && index == 1

        row.div(image_cache: @provider)
      end
    end
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    @session.start
    first = JSON.parse(@session.list_items(0, generation, 0, 1)).first.fetch("provider")
    report(first, [])
    assert_predicate @store, :empty?
    fail_batch = true
    assert_raises(RuntimeError) { @session.list_items(0, generation, 0, 2) }
    assert_nil @store.snapshot
    assert_nil report(first, [])
    second = JSON.parse(@session.list_items(0, generation, 0, 1)).first.fetch("provider")
    refute_equal first.fetch("owner"), second.fetch("owner")
    report(second, [])
    assert_predicate @store, :empty?
    @session.list_items(0, generation, 0, 0)
    assert_nil @store.snapshot
    assert_nil report(second, [])
  end

  def test_lazy_views_share_an_owner_until_its_final_consumer_changes
    first, second = @provider, @provider
    @session = GPUI::Session.new do |ui|
      ui.container_query { |box, *_| first ? box.div(image_cache: first) : box.text("Empty") }
      ui.list(count: 1) { |row, _| row.image(:cover, cache: second) }
    end
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    @session.start
    query = JSON.parse(@session.container_content(0, generation, 100, 60)).fetch("provider")
    list = JSON.parse(@session.list_items(1, generation, 0, 1)).first.fetch("provider")
    assert_equal query.fetch("owner"), list.fetch("owner")
    report(list, [{ path: PNG, status: "ready" }])
    first = nil
    @session.container_content(0, generation, 100, 60)
    assert_equal :ready, @store[PNG].status
    second = GPUI::ImageProvider.new { PNG }
    replacement = JSON.parse(@session.list_items(1, generation, 0, 1)).first.fetch("provider")
    refute_equal list.fetch("owner"), replacement.fetch("owner")
    assert_nil @store.snapshot
    assert_nil report(list, [])
    report(replacement, [])
    assert_predicate second.store, :empty?
    @session.close
    assert_nil second.store.snapshot
  end

  def test_retained_late_references_do_not_block_a_new_provider_for_the_same_store
    selected = @provider
    @session = GPUI::Session.new do |ui|
      ui.container_query { |box, *_| box.div(image_cache: selected) }
      ui.uniform_list(count: 1) { |row, _| row.div(image_cache: selected) }
    end
    query = ->(gen) { JSON.parse(@session.container_content(0, gen, 100, 60)).fetch("provider") }
    list = ->(gen) { JSON.parse(@session.list_items(1, gen, 0, 1)).first.fetch("provider") }
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    @session.start
    previous = query.call(generation)
    assert_equal previous, list.call(generation)
    report(previous, [])
    selected = GPUI::ImageProvider.new(store: @store) { PNG }
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    current = query.call(generation)
    refute_equal previous.fetch("owner"), current.fetch("owner")
    assert_equal current, list.call(generation)
    assert_nil report(previous, [])
    assert_nil @store.snapshot
    report(current, [])
    assert_predicate @store, :empty?
    selected = @provider
    assert_raises(ArgumentError) { query.call(generation) }
    assert_predicate @store, :empty?
  end

  def report(binding, entries)
    @session.image_store_snapshot(binding.fetch("owner"), binding.fetch("revision"),
                                  JSON.generate(count: entries.size, empty: entries.empty?, entries:))
  end
end
