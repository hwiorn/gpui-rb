# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "gpui/element_guide"
require_relative "../script/native"

class NativeScopeTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  # allium:GPUI/ScopeMotion
  def test_timer_uses_a_live_curve_and_live_content_in_separate_segments
    demo("motion")
    timer = component("transition", "key" => "timer")
    curve = timer.dig("plan", "animations", 0, "easing")
    refute_equal curve.fetch("hook"), timer.fetch("render_frame").fetch("hook")
    assert_equal 8, timer.dig("plan", "animations", 1, "steps")
    @driver.press("Pause")
    fresh = component("transition", "key" => "timer").fetch("render_frame")
    assert_operator fresh.fetch("generation"), :>, timer.dig("render_frame", "generation"), "retire late frames"
    assert_equal "paused", component("transition", "key" => "track").dig("plan", "playback")
    @driver.press("Resume")
    assert_equal "running", component("transition", "key" => "track").dig("plan", "playback")
  end

  # allium:GPUI/ScopeComposition
  def test_measured_region_composes_a_field_and_an_interactive_canvas
    demo("layers")
    assert_equal true, component("container_query").fetch("fractional")
    @driver.measure_container(width: 300, height: 120)
    body = component("container_query").fetch("children")
    assert_equal "Horizontal position (px)", component("input", {}, body).fetch("placeholder")
    hit = component("interactive", {}, body)
    assert_kind_of Integer, component("measured_canvas", {}, hit).fetch("hook")
    nested = component("list", {}, body)
    assert_equal 9, nested.fetch("count")
    @driver.list_item(4)
    @driver.press("Set marker to 180 px")
    @driver.measure_container(width: 263, height: 99)
    assert_equal "180", component("input").fetch("content")
    assert_equal nested.fetch("owner"), component("list").fetch("owner"), "keep viewport identity on remeasurement"
    assert_equal 263, component("list").fetch("width")
    assert @driver.text?("Container: 263.00 by 99.00 — click to move the marker")
  end

  # allium:GPUI/ScopeCache
  def test_preload_and_clear_target_the_same_provider
    demo("cache")
    first = component("image_cache").fetch("store")
    @driver.press("Preload")
    load = component("image_cache").fetch("store")
    assert_equal first.fetch("owner"), load.fetch("owner")
    assert_operator load.fetch("revision"), :>, first.fetch("revision")
    lookups = load.fetch("commands")
    assert_equal 3, lookups.size
    assert_equal 3, lookups.map { |command| command.fetch("path") }.uniq.size
    @driver.press("Clear")
    cleared = component("image_cache").fetch("store")
    assert_equal load.fetch("owner"), cleared.fetch("owner")
    assert_operator cleared.fetch("revision"), :>, load.fetch("revision")
  end

  # allium:GPUI/ScopeImages
  def test_registry_rejection_opens_a_retry_control_and_the_same_asset_can_load
    demo("media")
    present = component("image", "fit" => "fill")
    assert present["bytes"]
    assert_raises(ArgumentError) { @driver.press("Load preview") }
    @driver.press("Hide preview")
    assert @driver.text?("No preview")
    @driver.press("Load preview")
    assert_equal present["bytes"], component("image", "fit" => "fill").fetch("bytes")
  end

  # allium:GPUI/ScopeDrag
  def test_same_window_transfer_preserves_the_original_state
    demo("drag")
    assert @driver.text?("Review 0")
    @driver.drag(0, to: 1)
    assert @driver.text?("Review 0")
    @driver.drag(2, to: 1)
    assert @driver.text?("Review 1")
    sources = descendants(JSON.parse(@driver.snapshot)).select { |node| node["kind"] == "draggable" }
    local = sources.find { |node| node.dig("preview", "live") }
    refute_nil local
    refute local.fetch("external")
  end

  # allium:GPUI/ScopeActions
  def test_action_scope_preserves_the_binding_payload_when_bubbling_changes
    demo("events")
    binding = component("event_scope", "key_context" => "Pad").dig("bindings", "enter")
    assert_equal "Enter", binding.dig("payload", "source")
    @driver.press("Stop at pad")
    assert_equal binding, component("event_scope", "key_context" => "Pad").dig("bindings", "enter")
    assert @driver.text?("Pad · stops bubbling")
    assert_raises(ArgumentError) { @driver.press("Stop at pad") }
    @driver.press("Allow bubbling")
    assert_equal binding, component("event_scope", "key_context" => "Pad").dig("bindings", "enter"), "preserve bindings on redraw"
  end

  # allium:GPUI/ScopeStyle
  def test_custom_element_rebuilds_with_its_styling_and_new_paint_generation
    demo("custom")
    before = component("custom_element")
    @driver.press("Add 10%")
    new_meter = component("custom_element")
    assert_equal before.fetch("style"), new_meter.fetch("style")
    assert_operator new_meter.fetch("generation"), :>, before.fetch("generation")
    assert @driver.text?("72% used")
  end

  # allium:GPUI/ScopeTips
  def test_tooltip_and_link_controls_share_the_owning_view
    demo("tips")
    assert_equal 0x444444, component("text", "content" => "Neutral").dig("style", "background")
    @driver.press_link("Ocean")
    assert_equal 0x173753, component("text", "content" => "Ocean").dig("style", "background")
    @driver.press("Reset")
    assert_equal 0x444444, component("text", "content" => "Neutral").dig("style", "background")
    assert_raises(ArgumentError) { @driver.press("Apply palette") }
    @driver.hover("Ocean", true).hover("Ocean", false)
    assert_raises(ArgumentError, "leave must hide the hoverable controls") { @driver.press("Apply palette") }
    ranges = component("interactive_text").fetch("links")
    assert_equal [[0, 9], [9, 14]], ranges.map { |link| link.values_at("start", "end") }
    @driver.hover("Ocean", true).press("Apply palette")
    assert_equal 0x173753, component("text", "content" => "Ocean").dig("style", "background")
  end

  # allium:GPUI/ScopeAccess
  def test_accessible_children_keep_their_ids_and_active_descendant_across_changes
    demo("a11y")
    pair = -> { component("accessible").dig("a11y", "children", 0) }
    before = pair.call
    assert_equal %w[left right], before.fetch("children").map { |child| child.fetch("id") }
    assert_equal "left", before.fetch("active_child")
    focus_ids = ->(tree) { tree.fetch("children").map { |child| child.dig("actions", "focus") } }
    callbacks = focus_ids.call(before)
    assert callbacks.all?(Integer), "verify focus handlers without simulating OS delivery"
    @driver.press("Raise")
    assert_empty callbacks & focus_ids.call(pair.call), "replacing a subtree must retire its callbacks"
    assert_equal before.fetch("active_child"), pair.call.fetch("active_child")
    assert_equal before.dig("children", 0, "numeric_value") + 1, pair.call.dig("children", 0, "numeric_value")
  end

  # allium:GPUI/ScopeRows
  def test_model_mutation_keeps_row_observations_after_requesting_full_measurement
    demo("list")
    @driver.press("Append five")
    assert_equal 45, component("list").fetch("count")
    @driver.press("Measure all")
    state = component("list").fetch("variable")
    assert_equal "measure_all", state.fetch("commands").last.fetch("kind")
    assert_equal [0, 1], state.fetch("observe")
    @driver.list_item(44)
    [-1, 45].each { |index| assert_raises(IndexError, "out-of-range indices") { @driver.list_item(index) } }
  end

  # allium:GPUI/ScopeMedia
  def test_named_mark_and_live_channel_are_rendered_next_to_a_surface
    demo("media")
    icon = component("svg")
    assert_includes icon.fetch("source"), "<path"
    curve = icon.dig("transform", "alpha_easing")
    assert_kind_of Hash, curve
    assert_kind_of Integer, curve.fetch("hook")
    before = component("surface").fetch("nv12")
    @driver.press("Grayscale")
    refute_equal before, component("surface").fetch("nv12")
    assert_equal icon.fetch("source"), component("svg").fetch("source")
    assert_raises(ArgumentError, "a pitch shorter than the luma row cannot describe a surface") do
      GPUI::PixelBuffer.from_planes(width: 2, height: 2, luma: "abcd", luma_stride: 1, chroma: "xy")
    end
  end

  # allium:GPUI/ScopeText
  def test_range_layers_are_applied_to_the_actual_measured_runs
    demo("text")
    rich = component("text_layout", "id" => "runs").fetch("rich")
    assert_equal "runs", rich.fetch("mode")
    runs = rich.fetch("spans")
    assert_equal "Courier", runs.last.fetch("font")
    assert_equal true, runs.last.fetch("italic")
    assert runs.first.fetch("background")
    previous = component("interactive_text").dig("links", 0, "id")
    @driver.press_link("the highlighted text")
    refute_equal previous, component("interactive_text").dig("links", 0, "id")
    assert_equal rich, component("text_layout", "id" => "runs").fetch("rich"), "redraw preserves glyph styling"
    assert @driver.text?("Link: Highlight: 8 bytes")
  end

  # allium:GPUI/ScopeUniform
  def test_sampled_rows_flip_without_materializing_the_entire_model
    demo("uniform")
    list = component("list")
    assert_equal "auto", list.fetch("row_height")
    assert_equal 250_000, list.fetch("count")
    assert_equal [nil, 336], list.values_at("width", "height"), "sampled rows respect the viewport dimensions"
    refute list.dig("uniform", "y_flipped")
    @driver.press("Flip order")
    assert component("list").dig("uniform", "y_flipped")
    @driver.list_item(249_999)
    @driver.press("Record 250000")
    assert @driver.text?("Selected record 250000")
  end

  # allium:GPUI/ScopeCredits
  def test_credits_are_available_in_both_gems_and_distinguish_sources_from_unconfirmed_notices
    Dir.chdir(ROOT) do
      artifacts = [Native.spec.files, Native.shared_files]
      artifacts.each do |files|
        assert_empty %w[CREDITS.md LICENSE ext/gpui/LICENSE-APACHE docs/native-sources.md examples/catalog.json] - files
      end

      credits = File.read("CREDITS.md")
      assert_includes File.read("README.md"), "](CREDITS.md)"
      %w[docs/notices.md examples/CATALOG.md].each { |file| assert_includes File.read(file), "](../CREDITS.md)" }
      assert_includes credits, File.readlines("LICENSE")[2].strip
      assert_includes credits, File.readlines("ext/gpui/src/input.rs")[1].delete_prefix("// ").strip
      assert_includes credits, "gpui/0.3.0/source/examples/input.rs"
      assert_includes credits, "](ext/gpui/LICENSE-APACHE)"
      catalog = JSON.parse(File.read("examples/catalog.json"))
      %w[gpui_revision awesome_revision].each { |revision| assert_includes credits, catalog.fetch(revision) }
      catalog.fetch("community").each { |entry| assert_includes credits, entry.fetch("source") }
      assert_includes credits, "THIRD_PARTY_NOTICES.json"
      assert_includes credits, "](docs/native-sources.md)"
      assert_includes credits, "Copyright © 2019 The Pathfinder Project Developers."
      assert_includes credits, "Copyright © 2020 The Pathfinder Project Developers."

      packages = JSON.parse(File.read("script/licenses/attribution.json")).keys
      unconfirmed = packages.reject { |name| name.start_with?("pathfinder_geometry ") }
      assert_equal unconfirmed.sort, credits.scan(%r{\[([\w-]+ [\d.]+)\]\(https://crates\.io/crates/}).flatten.sort
      unconfirmed.each do |package|
        name, version = package.split
        assert_includes credits, "[#{package}](https://crates.io/crates/#{name}/#{version})"
      end
    end
  end

  # allium:GPUI/ScopeInventory
  def test_every_previously_scoped_operation_resolves_to_a_typed_route_and_runtime_suite
    guides = %w[element-methods element-crate].map do |doc|
      GPUI::ElementGuide.read(File.join(ROOT, "docs", "#{doc}.md")).to_h { |entry| [entry.qualified_name, entry] }
    end
    upstream, extra = guides
    cases = [
      ["motion", "with_easing", %w[animation::Animation::with_easing]],
      ["motion", "render_frame:", %w[animation::AnimationExt::with_animation
        animation::AnimationExt::with_animations animation::AnimationExt::with_spring]],
      ["motion", "GPUI.map_element", %w[animation::AnimationElement::map_element
        animation::SpringAnimationElement::map_element]],
      ["drawing_hooks", "measured_canvas", %w[canvas::canvas]],
      ["container_query", "fractional:", %w[container_query::container_query]],
      ["image_provider", "ImageProvider", %w[div::Div::image_cache image_cache::image_cache img::Img::image_cache]],
      ["image_store", "pixels", %w[image_cache::ImageCacheItem::get image_cache::ImageCacheItem::use_image
        image_cache::RetainAllImageCache::load]],
      ["image_store", "remove_asset", %w[img::ImageSource::remove_asset]],
      ["image", "registry:", %w[img::img]],
      ["image", "ImageRegistry", %w[img::Img::extensions_for]],
      ["image", "ImageStyle", %w[img::StyledImage::image_style]],
      ["image", "image_content", %w[img::StyledImage::with_fallback img::StyledImage::with_loading]],
      ["drag", "DragChannel", %w[interactivity::DragMoveEvent::drag interactivity::DragMoveEvent::dragged_item
        interactivity::InteractiveElement::can_drop interactivity::InteractiveElement::on_drag_move
        interactivity::InteractiveElement::on_drop interactivity::Interactivity::can_drop
        interactivity::Interactivity::on_drag_move interactivity::Interactivity::on_drop]],
      ["drag", "drag_over:", %w[interactivity::InteractiveElement::drag_over
        interactivity::InteractiveElement::group_drag_over]],
      ["drag", "external_drag_payload:", %w[interactivity::Interactivity::external_drag_payload
        interactivity::StatefulInteractiveElement::external_drag_payload]],
      ["drag", "preview:", %w[interactivity::Interactivity::on_drag
        interactivity::StatefulInteractiveElement::on_drag]],
      ["drag", "auxiliary", %w[interactivity::Interactivity::on_aux_click
        interactivity::StatefulInteractiveElement::on_aux_click]],
      ["event_scope", "ScopeAction", %w[interactivity::InteractiveElement::capture_action
        interactivity::InteractiveElement::on_action interactivity::InteractiveElement::on_boxed_action
        interactivity::Interactivity::capture_action interactivity::Interactivity::on_action
        interactivity::Interactivity::on_boxed_action]],
      ["event_scope", "debug_selectors?", %w[interactivity::InteractiveElement::debug_selector]],
      ["custom_element", "ComputedStyle", %w[interactivity::Interactivity::compute_style]],
      ["custom_element", "source_location", %w[interactivity::Interactivity::source_location]],
      ["tooltip", "hoverable:", %w[interactivity::Interactivity::tooltip
        interactivity::Interactivity::hoverable_tooltip interactivity::Interactivity::tooltip_show_delay
        interactivity::StatefulInteractiveElement::tooltip
        interactivity::StatefulInteractiveElement::hoverable_tooltip
        interactivity::StatefulInteractiveElement::tooltip_show_delay]],
      ["interactive_text", "on_hover:", %w[text::InteractiveText::new text::InteractiveText::on_click
        text::InteractiveText::on_hover text::InteractiveText::tooltip]],
      ["accessibility", "requests:", %w[interactivity::StatefulInteractiveElement::on_a11y_action]],
      ["accessibility", "active_child:", %w[interactivity::StatefulInteractiveElement::a11y_synthetic_children]],
      ["lists", "item_key:", %w[list::list]],
      ["list_state", "focus_handle", %w[list::ListState::splice_focusable]],
      ["list_state", "measure_all", %w[list::ListState::measure_all]],
      ["list_state", "observe_items", %w[list::ListState::bounds_for_item list::ListState::item_is_above_viewport
        list::ListState::item_is_below_viewport]],
      ["pixel_surface", "PixelBuffer.from_planes", %w[surface::surface]],
      ["svg", "assets:", %w[svg::svg svg::Svg::external_path svg::Svg::path]],
      ["svg", "alpha_easing:", %w[svg::Svg::with_timed_transformation svg::TimedTransformation::with_alpha_easing
        svg::TimedTransformation::with_easing svg::TimedTransformation::with_rotation_easing
        svg::TimedTransformation::with_scale_easing svg::TimedTransformation::with_translation_easing]],
      ["rich_text", "font_family", %w[text::StyledText::new text::StyledText::with_highlights
        text::StyledText::with_default_highlights text::StyledText::with_font_family_overrides
        text::StyledText::with_runs]],
      ["text_layout", "position_for_index", %w[text::TextLayout::index_for_position
        text::TextLayout::position_for_index]],
      ["text_layout", "line_layouts", %w[text::TextLayout::line_layout_for_index text::TextLayout::line_layouts]],
      ["uniform", "row_height: :auto", %w[uniform_list::uniform_list]],
      ["uniform", "UniformListDecoration.interactive", %w[uniform_list::UniformList::with_decoration
        uniform_list::UniformListDecoration::compute]],
      ["uniform", "logical_scroll_top_index", %w[uniform_list::UniformListScrollHandle::logical_scroll_top_index]]
    ]
    names = cases.flat_map(&:last)
    assert_equal names.uniq, names, "a declaration must not be counted twice"
    assert_equal 86, names.size
    assert_equal 77, (names & upstream.keys).size
    assert_equal 9, (names & extra.keys).size
    cases.each do |signature, term, operations|
      assert File.size?(File.join(ROOT, "sig", "#{signature}.rbs")), "missing signature for #{operations.join(', ')}"
      operations.each do |name|
        entry = upstream.fetch(name) { extra.fetch(name) }
        assert_equal "Ruby", entry.route, "#{name}: wrong route label"
        assert_includes entry.details, term, name
        assert_includes entry.details, "[RBS](../sig/#{signature}.rbs)", name
        refute_nil GPUI::ElementGuide.sample_for(entry, name.split("::")), name
      end
    end
    %w[container_query::container_query list::list uniform_list::uniform_list].each do |name|
      details = upstream.fetch(name).details
      assert_match(/nest/i, details, name)
      assert_includes details, "ui.scroll", name
    end
    assert_includes upstream.fetch("surface::surface").details, "with_native"
    # These belong to script/check.rb's native_*.rb discovery, not a separate opt-in task.
    suites = {
      "animated_content" => "ScopeMotion",
      "measured_children" => "ScopeComposition",
      "image_provider" => "ScopeCache",
      "image_registry" => "ScopeImages",
      "drag_channel" => "ScopeDrag",
      "scope_actions" => "ScopeActions",
      "computed_style" => "ScopeStyle",
      "hover_content" => "ScopeTips",
      "accessible_requests" => "ScopeAccess",
      "list_focus" => "ScopeRows",
      "pixel_buffer" => "ScopeMedia",
      "inline_layout" => "ScopeText",
      "uniform_overlays" => "ScopeUniform"
    }
    suites.each do |suite, rule|
      ["native_#{suite}_test.rb", "platform/native_#{suite}.rb"].each do |file|
        source = File.read(File.join(ROOT, "test", file))
        assert_includes source, "# allium:GPUI/#{rule}", file
      end
    end
  end

  def teardown
    @driver&.close
  end

  private

  def demo(name)
    @driver = GPUI::Testing::Driver.load(File.join(ROOT, "examples", "native_#{name}.rb"))
  end

  def component(kind, properties = {}, root = JSON.parse(@driver.snapshot))
    match = descendants(root).find do |node|
      node["kind"] == kind && properties.all? { |key, value| node[key] == value }
    end
    match || flunk("Missing #{kind} #{properties}")
  end

  def descendants(node)
    return node.flat_map { |item| descendants(item) } if node.is_a?(Array)
    return [] unless node.is_a?(Hash)

    [node, *node.values.flat_map { |item| descendants(item) }]
  end
end
