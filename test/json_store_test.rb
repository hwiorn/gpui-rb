# frozen_string_literal: true

require "gpui"
require "minitest/autorun"
require "open3"
require "timeout"
require "tmpdir"

class JsonStoreTest < Minitest::Test
  FORMAT = "gpui.board"

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "board.json")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def store(**options)
    GPUI::JsonStore.new(@path, format: FORMAT, **options)
  end

  # allium:GPUI/WorkbenchRelease
  def test_apps_without_project_files_can_use_a_minimal_runtime
    script = <<~'RUBY'
      module Kernel
        alias_method :load_feature, :require
        def require(name)
          raise LoadError, name if %w[digest/sha2 tempfile].include?(name)

          load_feature(name)
        end
      end
      require "gpui"
      GPUI.build { |ui| ui.text("Ready") }
    RUBY
    log, status = Open3.capture2e(RbConfig.ruby, "-I#{File.expand_path("../lib", __dir__)}", "-e", script)
    assert status.success?, log
  end

  def test_explicit_round_trip
    handle = store
    assert_empty Dir.children(@dir)
    assert_equal @path, handle.path
    assert_predicate handle.path, :frozen?
    assert_raises(Errno::ENOENT) { handle.read }
    data = { "cards" => [{ "title" => "서울", "count" => 3, "done" => false }], "etc" => [nil, true, 1.25] }
    assert_equal handle.write(data), File.size(@path)
    assert_equal({ "format" => FORMAT, "version" => 1, "data" => data }, JSON.parse(File.binread(@path)))
    assert_equal data, store.read
    handle.write({})
    assert_equal({}, handle.read)
    assert_equal ["board.json"], Dir.children(@dir)
  end

  def test_stale_missing_and_replaced
    handle = store
    handle.write("a" => 1)
    assert_raises(GPUI::JsonStore::Conflict) { store.write({}) }
    other = store
    other.read
    handle.write("a" => 2)
    assert_raises(GPUI::JsonStore::Conflict) { other.write({}) }
    assert_equal({ "a" => 2 }, other.read)
    File.open(@path, "ab") { |f| f.write(" ") }
    assert_raises(GPUI::JsonStore::Conflict) { other.write({}) }
    other.read
    File.rename(@path, @path + ".old")
    FileUtils.cp(@path + ".old", @path)
    assert_raises(GPUI::JsonStore::Conflict) { other.write({}) }
    File.unlink(@path)
    assert_raises(GPUI::JsonStore::Conflict) { handle.write({}) }
    refute File.exist?(@path)
  end

  def test_competing_creates_and_updates
    2.times do |round|
      handles = Array.new(4) { store }
      handles.each(&:read) if round == 1
      writers = handles.each_with_index.map do |handle, index|
        Thread.new do
          handle.write("round" => round, "index" => index)
          index
        rescue GPUI::JsonStore::Conflict
          nil
        end
      end
      winners = writers.map(&:value).compact
      assert_equal 1, winners.size
      assert_equal({ "round" => round, "index" => winners.first }, store.read)
      assert_equal ["board.json"], Dir.children(@dir)
    end
  end

  # allium:GPUI/Conflict
  def test_identity_hash_with_duplicate_json_names_never_loses_a_value
    duplicates = {}.compare_by_identity
    duplicates["field".dup] = 1
    duplicates["field".dup] = 2
    assert_equal 2, duplicates.size
    handle = store
    assert_raises(ArgumentError) { handle.write(duplicates) }
    refute_path_exists @path
    handle.write("kept" => true)
    assert_raises(ArgumentError) { handle.write("nested" => [duplicates]) }
    assert_equal({ "kept" => true }, handle.read)
  end

  def test_a_busy_store_does_not_wait_on_the_ui_thread
    handle = store
    handle.write("one" => 1)
    File.open(@path, "r+") do |other|
      assert other.flock(File::LOCK_EX | File::LOCK_NB)
      Timeout.timeout(2) do
        assert_raises(GPUI::JsonStore::Conflict) { handle.write("two" => 2) }
        assert_raises(GPUI::JsonStore::Conflict) { store.read }
      end
    end
    assert_equal({ "one" => 1 }, store.read)
    handle.write("three" => 3)
    assert_equal({ "three" => 3 }, store.read)
    assert_equal ["board.json"], Dir.children(@dir)
  end

  def test_bad_writes_preserve_file
    handle = store(max_bytes: 256)
    handle.write({})
    bytes = File.binread(@path)
    cycle = []
    cycle << cycle
    [Float::NAN, Float::INFINITY, :symbol, Object.new, { key: 1 }, "\xff".b, cycle,
     "x" * 256, 70.times.reduce(nil) { |v, _| [v] }].each do |value|
      assert_raises(ArgumentError) { handle.write("nested" => value) }
    end
    assert_raises(ArgumentError) { handle.write([]) }
    assert_equal bytes, File.binread(@path)
    handle.write("ok" => true)
    assert_equal ["board.json"], Dir.children(@dir)
  end

  def test_bad_reads_do_not_adopt_or_replace
    valid = { "format" => FORMAT, "version" => 1, "data" => {} }
    [valid.merge("version" => 1.0), valid.merge("format" => "other"), valid.merge("data" => []),
     valid.merge("extra" => "lost"), valid.merge("data" => {"x" => "a" * 256})].each do |bad|
      File.binwrite(@path, JSON.generate(bad))
      assert_raises(ArgumentError) { store(max_bytes: 256).read }
    end
    ['{}', '[]', 'null', 'not JSON', "\xff".b, '{"format":"gpui.board","version":1,"data":{/*x*/}}',
     '{"format":"gpui.board","version":1,"data":{"x":1,"x":2}}',
     '{"format":"gpui.board","version":1,"data":{"x":1e999}}',
     JSON.generate(valid.merge("data" => {"x" => 70.times.reduce(nil) { |v, _| [v] }}))].each do |bad|
      File.binwrite(@path, bad)
      reader = store
      assert_raises(ArgumentError) { reader.read }
      assert_raises(GPUI::JsonStore::Conflict) { reader.write({}) }
      assert_equal bad.b, File.binread(@path)
    end
  end

  def test_rejects_nonregular_targets
    target = @path + ".target"
    File.write(target, "untouched")
    File.symlink(target, @path)
    assert_raises(IOError) { store.read }
    assert_raises(GPUI::JsonStore::Conflict) { store.write({}) }
    assert_equal "untouched", File.read(target)
    if File.respond_to?(:mkfifo)
      File.unlink(@path)
      File.mkfifo(@path)
      assert_raises(IOError) { store.read }
      assert_raises(GPUI::JsonStore::Conflict) { store.write({}) }
    end
  end

  def test_json_additions_remain_plain_data
    value = {"url" => 'https://example.test/a/*b*/', "json_class" => "Object", "nested" => [{"ok" => true}]}
    handle = store
    handle.write(value)
    result = handle.read
    assert_instance_of Hash, result
    assert_instance_of Hash, result.fetch("nested").first
    assert_equal value, result
  end

  def test_failed_commit_preserves_previous_data
    handle = store
    handle.write("v" => 1)
    failing = Class.new(GPUI::JsonStore) do
      private def replace(_source)
        raise IOError, "simulated I/O failure"
      end
    end.new(@path, format: FORMAT)
    failing.read
    assert_raises(IOError) { failing.write("v" => 2) }
    assert_equal ["board.json"], Dir.children(@dir)
    assert_equal({ "v" => 1 }, handle.read)
  end

  def test_options
    [0, -1, 1.2].each { |size| assert_raises(ArgumentError) { store(max_bytes: size) } }
    ["", " ", 3].each { |id| assert_raises(ArgumentError) { GPUI::JsonStore.new(@path, format: id) } }
  end

  # Windows cannot replace an open file, so the store closes it just before.
  if RUBY_PLATFORM.match?(/mingw|mswin/)
    # allium:GPUI/JsonStore
    def test_no_other_store_writes_between_closing_and_replacing
      Dir.mktmpdir do |dir|
        folder = File.join(dir, "data")
        other = File.join(dir, "alias")
        Dir.mkdir(folder)
        system("cmd", "/c", "mklink", "/J", other.tr("/", "\\"), folder.tr("/", "\\"), out: File::NULL, exception: true)
        file = File.join(folder, "State.json")
        store = GPUI::JsonStore.new(file, format: "test")
        store.write({ "by" => "first" })
        %w[State.json state.json].each do |name|
          late = GPUI::JsonStore.new(File.join(other, name), format: "test")
          late.read
          refused = []
          between_closing_and_replacing(lambda {
            refused << assert_raises(GPUI::JsonStore::Conflict) { late.write({ "by" => "late" }) }
            File.delete(file)
            fresh = GPUI::JsonStore.new(File.join(other, name), format: "test")
            refused << assert_raises(GPUI::JsonStore::Conflict) { fresh.write({ "by" => "fresh" }) }
          }) { store.write({ "by" => name }) }
          assert_equal ["file is busy"] * 2, refused.map(&:message)
          assert_equal({ "by" => name }, GPUI::JsonStore.new(file, format: "test").read)
        end
        assert_equal ["State.json"], Dir.children(folder)
      end
    end

    def between_closing_and_replacing(action)
      rename = File.method(:rename)
      File.define_singleton_method(:rename) do |*paths|
        File.define_singleton_method(:rename, rename)
        action.call
        rename.call(*paths)
      end
      yield
    ensure
      File.define_singleton_method(:rename, rename)
    end
  end
end
