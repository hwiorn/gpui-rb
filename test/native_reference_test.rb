# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "tmpdir"
require "digest"
require "json"
require_relative "../script/element_inventory"

class NativeReferenceTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SAMPLES = %w[a11y cache custom drag events layers list media motion scroll text tips uniform].freeze

  def invoke(*args)
    Dir.mktmpdir do |cwd|
      Open3.capture3(RbConfig.ruby, "#{ROOT}/bin/gpui", *args, chdir: cwd)
    end
  end

  def components(frame)
    case frame
    when Hash
      [frame, *frame.values.flat_map { |part| components(part) }]
    when Array
      frame.flat_map { |part| components(part) }
    else
      []
    end
  end

  # allium:GPUI/ModuleGuides
  def test_each_native_module_guide_opens_a_frame_with_its_primitive
    expected = {
      "anchored" => "anchored", "animation" => "transition", "canvas" => "measured_canvas",
      "container_query" => "container_query", "deferred" => "deferred", "div" => "div",
      "image_cache" => "image_cache", "img" => "image", "interactivity" => "event_scope",
      "list" => "list", "surface" => "surface", "svg" => "svg", "text" => "text_layout",
      "uniform_list" => "list"
    }
    guide, err, status = invoke("elements")
    assert status.success?, err
    routes = guide.scan(/^(\w+)\s+\d+\s+gpui example --inspect (native\/\w+)$/).to_h
    assert_equal expected.keys.sort, routes.keys.sort

    samples = routes.values.uniq.to_h do |id|
      raw, err, status = invoke("example", "--inspect", id)
      assert status.success?, err
      [id, components(JSON.parse(raw))]
    end
    missing = expected.reject do |mod, kind|
      samples.fetch(routes.fetch(mod)).any? do |node|
        node["kind"] == kind && (kind != "list" || node["row_height"].nil? == (mod == "list"))
      end
    end
    assert_empty missing, "Native guide links to an example without its primitive"
  end

  # allium:GPUI/SurfaceGuide
  def test_surface_guide_changes_chroma_and_fit_independently
    require "gpui/testing"
    guide, err, status = invoke("elements", "surface::Surface::object_fit")
    assert status.success?, err
    sample = guide[/gpui example --inspect (native\/\w+)/, 1]
    refute_nil sample
    path, err, status = invoke("example", "--path", sample)
    assert status.success?, err
    driver = GPUI::Testing::Driver.load(path.strip)
    preview = lambda do
      nodes = components(JSON.parse(driver.snapshot)).select { |node| node["kind"] == "surface" }
      assert_equal 1, nodes.size, "The suggested example must have an NV12 surface"
      nodes.first
    end
    color = preview.call
    y = color.fetch("width") * color.fetch("height")
    pixels = [color.fetch("nv12")].pack("H*")
    assert_equal y * 3 / 2, pixels.bytesize
    assert_operator pixels.byteslice(0, y).bytes.uniq.size, :>, 1
    assert_equal "contain", color.fetch("fit", "contain")
    driver.press("Grayscale")
    muted = preview.call
    grayscale = [muted.fetch("nv12")].pack("H*")
    assert_equal pixels.byteslice(0, y), grayscale.byteslice(0, y)
    assert_equal [128], grayscale.byteslice(y..).bytes.uniq
    refute_equal pixels, grayscale
    driver.press("Cover")
    assert_equal muted.merge("fit" => "cover"), preview.call
    driver.press("Color")
    assert_equal color.merge("fit" => "cover"), preview.call
    driver.press("Contain")
    assert_equal color, preview.call
  ensure
    driver&.close
  end

  # allium:GPUI/NativeCoverage
  def test_search_by_native_module_trait_or_operation
    list, err, status = invoke("elements")
    assert status.success?, err
    assert_includes list, "280 upstream"
    assert_includes list, "34 crate-only"
    assert_match(/^interactivity\s+156\b/, list)
    report, err, status = invoke("elements", "ListState::scroll_to_reveal_item")
    assert status.success?, err
    assert_includes report, "list::ListState::scroll_to_reveal_item"
    assert_includes report, "sig/list_state.rbs"
    assert_includes report, "native/list"
    refute_includes report, "ListState::scroll_by"
    report, err, status = invoke("elements", "with_scale_easing")
    assert status.success?, err
    assert_includes report, "0.3.0"
    assert_includes report, "scale_easing:"
    report, err, status = invoke("elements", "Img::extensions_for")
    assert status.success?, err
    assert_includes report, "[Ruby, upstream]"
    assert_includes report, "ImageRegistry"
    assert_includes report, "extensions_for"
    assert_includes report, "default"
    report, err, status = invoke("elements", "on_click")
    assert status.success?, err
    assert_includes report, "InteractiveText::on_click"
    assert_includes report, "StatefulInteractiveElement::on_click"
    ["../../README", "does_not_exist", ".*", ""].each do |invalid|
      _, err, status = invoke("elements", invalid)
      refute status.success?
      assert_match(/unknown element/, err)
    end
  end

  def test_lookup_suggests_the_example_that_uses_the_requested_operation
    {
      "aria_label" => "a11y", "hoverable_tooltip" => "tips",
      "on_drag_move" => "drag", "Interactivity::request_layout" => "custom",
      "ScrollHandle::offset" => "scroll", "on_mouse_down" => "events",
      "InteractiveText::tooltip" => "text", "img::ImageSource::remove_asset" => "cache"
    }.each do |operation, sample|
      out, err, status = invoke("elements", operation)
      assert status.success?, err
      assert_includes out, "gpui example --inspect native/#{sample}", operation
    end
    out, err, status = invoke("elements", "__hash_text_macro_location_unstable_do_not_use")
    assert status.success?, err
    refute_includes out, "example --inspect"
  end

  def test_installed_source_evidence_has_no_checkout_only_links
    files = Dir.chdir(ROOT) { Gem::Specification.load("gpui.gemspec").files }
    doc = File.read(File.join(ROOT, "docs/native-sources.md"))
    assert_includes doc, "https://github.com/servo/pathfinder/tree/1cd5966d3d7c3d395b6886d1ed63eb7b306f9be3/geometry"
    doc.scan(/\]\(([^)]+)\)/).flatten.each do |link|
      next if link.start_with?("https://", "#")

      assert_includes files, File.expand_path(link, "/docs").delete_prefix("/")
    end
  end

  def test_native_examples_are_available_offline_and_reject_path_traversal
    examples, err, status = invoke("examples", "native")
    assert status.success?, err
    assert_equal SAMPLES.map { |s| "native/#{s}" }, examples.lines.map { |s| s.split.first }
    SAMPLES.each do |id|
      path, err, status = invoke("example", "--path", "native/#{id}")
      assert status.success?, err
      assert_equal "#{ROOT}/examples/native_#{id}.rb", path.strip
    end
    out, err, status = invoke("example", "--inspect", "native/custom")
    assert status.success?, err
    assert_includes JSON.parse(out).to_s, "custom_element"
    _, err, status = invoke("example", "--path", "native/../hello_world")
    refute status.success?
    assert_match(/unknown example/, err)
    files = Dir.chdir(ROOT) { Gem::Specification.load("gpui.gemspec").files }
    required = %w[docs/element-methods.md docs/element-crate.md docs/native-sources.md]
    assert_empty required + SAMPLES.map { |s| "examples/native_#{s}.rb" } - files
  end

  def test_declaration_lookup_matches_pinned_inventory_without_regenerating_it
    require_relative "../lib/gpui/element_guide"

    upstream = GPUI::ElementGuide.read(File.join(ROOT, "docs/element-methods.md"))
    locked = GPUI::ElementGuide.read(File.join(ROOT, "docs/element-crate.md"))
    assert_equal 280, upstream.size
    assert_equal 34, locked.size
    names = upstream.map(&:qualified_name).sort
    assert_equal ElementInventory::BASELINES.fetch("Upstream"), Digest::SHA256.hexdigest(names.join("\n") + "\n")
    assert_equal ["text::__hash_text_macro_location_unstable_do_not_use"],
                 upstream.select { |entry| entry.route == "Hidden" }.map(&:qualified_name)
    assert_equal ["img::ImageSource::is_asset_cached"],
                 locked.select { |entry| entry.route == "Hidden" }.map(&:qualified_name)
    [upstream, locked].each do |entries|
      assert_equal entries.size, entries.map(&:qualified_name).uniq.size
      entries.each do |entry|
        next if entry.route == "Hidden"

        assert entry.details.include?("[RBS]("), entry.qualified_name
      end
    end
    assert_empty names.map { |n| ElementInventory.normalized(n) } & locked.map { |e| ElementInventory.normalized(e.qualified_name) }
  end
end
