# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "open3"
require "tmpdir"

class ExamplesCatalogTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def with_app(name)
    driver = GPUI::Testing::Driver.load("#{ROOT}/examples/#{name}.rb")
    yield driver
  ensure
    driver&.close
  end

  # allium:GPUI/EnglishSamples
  def test_samples_and_generated_studio_use_english_but_do_not_limit_input
    with_app("input") do |app|
      assert app.text?("Name")
      assert app.fill("Name", "서울").text?("Hello, 서울")
    end
    with_app("multiline") { |app| assert app.text?("Hello, world!\nWrite your first note here.") }
    with_app("rich_text") { |app| assert app.text?("Status: Ready · All systems online") }
    Dir.mktmpdir do |dir|
      _, err, result = Open3.capture3(RbConfig.ruby, "#{ROOT}/bin/gpui", "new", "night", "--template", "studio", chdir: dir)
      assert result.success?, err
      path = File.join(dir, "night/app.rb")
      assert_equal File.binread("#{ROOT}/examples/studio.rb"), File.binread(path)
      app = GPUI::Testing::Driver.load(path)
      assert app.texts.any? { |label| label.include?('Sky.new("Seoul")') }
      assert app.press("notes.md").texts.any? { |label| label.include?("Seoul · 22:15") }
    ensure
      app&.close
    end
  end

  def catalog
    JSON.parse(File.read("#{ROOT}/examples/catalog.json"))
  end

  def assert_cases(directory, entries)
    ids = entries.map { |entry| entry.fetch("name") }
    paths = Dir["#{ROOT}/examples/#{directory}/*.rb"].map { |path| File.basename(path, ".rb") }
    assert_equal paths.sort, ids.sort
    entries.each do |entry|
      name = entry.fetch("name")
      assert_match(/\A[a-z0-9_]+\z/, name)
      refute_empty entry.fetch("summary")
      refute_empty entry.fetch("scope")
      group = entry.fetch("group")
      file = "#{ROOT}/test/ports_#{group}_test.rb"
      assert_match(/^\s*def #{Regexp.escape(entry.fetch("test"))}$/, File.read(file), name)
    end
  end

  # allium:GPUI/GpuiPorts
  def test_rust_entrypoints_cover_every_official_program_once
    entries = catalog.fetch("official")
    assert_equal 47, entries.size
    assert_equal "6aa42c98805f7eddafad72376316d0c75cbb0975", catalog.fetch("gpui_revision")
    assert_cases("gpui", entries)
    names = entries.map { |entry| entry.fetch("upstream") }
    assert_equal 47, names.uniq.size
    assert_equal %w[image/image.rs svg/svg.rs view_example/view_example_main.rs], names.grep(%r{/}).sort
    entries.each do |entry|
      name = entry.fetch("name")
      assert_equal "#{name}.rs", entry.fetch("upstream") unless entry.fetch("upstream").include?("/")
      assert_match(/\A[0-9a-f]{64}\z/, entry.fetch("sha256"))
    end
    with_app("gpui/hello_world") { |app| assert app.text?("Hello, World!") }
  end

  # allium:GPUI/AwesomePorts
  def test_awesome_examples_have_pinned_sources_and_behavior
    entries = catalog.fetch("community")
    assert_equal "9795d9fcf7aca1bb4a30ee4f7e766eccbeba4491", catalog.fetch("awesome_revision")
    assert_equal %w[flowlist fxcalc markdown_viewer tallypad], entries.map { |e| e.fetch("name") }.sort
    assert_cases("awesome_gpui", entries)
    entries.each do |entry|
      assert_match(%r{\Ahttps://github.com/[^/]+/[^/]+/blob/[0-9a-f]{40}/.+\.rs\z}, entry.fetch("source"))
      with_app("awesome_gpui/#{entry.fetch('name')}") { |app| refute_empty app.texts }
    end
  end

  # allium:GPUI/ElementAudit
  def test_all_upstream_element_modules_are_accounted_for
    doc = File.read("#{ROOT}/docs/elements.md")
    names = %w[anchored animation canvas container_query deferred div image_cache img interactivity list surface svg text uniform_list]
    assert_equal names, doc.scan(/^\| \x60([a-z_]+)\x60 \| /).flatten.sort
    assert_includes doc, catalog.fetch("gpui_revision")
    assert_includes doc, "gpui 0.3.0"
  end

  def invoke(*args)
    Dir.mktmpdir do |dir|
      Open3.capture3(RbConfig.ruby, "#{ROOT}/bin/gpui", *args, chdir: dir)
    end
  end

  def test_inspection_forwards_arguments_to_the_example
    frame, err, status = invoke("example", "--inspect", "svg_animation", "--rerender", "--max-fps", "12")
    assert status.success?, err
    assert_equal 200, frame.scan('"mode":"rerender"').size
    assert_equal 200, frame.scan('"max_fps":12').size
  end

  # allium:GPUI/PortDelivery
  def test_example_catalog_cli_and_packaged_assets
    list, err, status = invoke("examples")
    assert status.success?, err
    assert_equal 51, list.lines.grep(%r{\A(?:gpui|awesome_gpui)/}).size
    assert_equal 13, list.lines.grep(%r{\Anative/}).size
    assert_equal 64, list.lines.size
    assert_match(/^gpui\/hello_world\s+/, list)
    assert_match(/^awesome_gpui\/flowlist\s+/, list)
    frame, err, status = invoke("example", "--inspect", "hello_world")
    assert status.success?, err
    assert_equal "root", JSON.parse(frame).fetch("kind")
    path, err, status = invoke("example", "--path", "awesome_gpui/flowlist")
    assert status.success?, err
    assert_equal "#{ROOT}/examples/awesome_gpui/flowlist.rb", path.chomp
    _, err, status = invoke("example", "--inspect", "../hello")
    refute status.success?
    assert_match(/unknown example/, err)
    files = Dir.chdir(ROOT) { Gem::Specification.load("gpui.gemspec").files }
    assets = Dir.chdir(ROOT) { Dir["examples/gpui/media/*"] }
    assert_equal 41, assets.size
    expected = %w[examples/catalog.json examples/CATALOG.md docs/elements.md] + assets
    expected.concat(Dir.chdir(ROOT) { Dir["examples/{gpui,awesome_gpui}/*.rb"] })
    assert_empty expected - files
  end
end
