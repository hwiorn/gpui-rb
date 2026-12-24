# frozen_string_literal: true

require "minitest/autorun"
require "fileutils"
require "tmpdir"
require "gpui/testing"
require "gpui/element_guide"
require_relative "../script/notices"

class NativeElementsTest < Minitest::Test
  SAMPLES = {
    a11y: %w[accessible button], cache: %w[image_cache], custom: %w[custom_element], drag: %w[draggable drop_target file_drop],
    events: %w[event_scope], layers: %w[div anchored deferred container_query measured_canvas],
    list: %w[list], media: %w[image svg], motion: %w[transition], scroll: %w[scroll scroll_anchor],
    text: %w[text_layout rich_text interactive_text], tips: %w[button], uniform: %w[list]
  }.freeze

  def visit(node)
    case node
    when Hash then [node["kind"], *node.values.flat_map { |value| visit(value) }].compact
    when Array then node.flat_map { |child| visit(child) }
    else []
    end
  end

  # allium:GPUI/NativeSources
  def test_attribution_index_is_pinned_to_the_package_lock
    assert_equal 17, NativeNotices::AUDIT.size
    NativeNotices::AUDIT.each do |name, entry|
      assert_equal NativeNotices.locked_checksum(name), entry.fetch("crate_sha256")
      assert_equal NativeNotices::SOURCES.fetch(name).fetch("commit"), entry.fetch("commit")
    end
    pathfinder = NativeNotices::AUDIT.fetch("pathfinder_geometry 0.5.1")
    notice = NativeNotices.verified_text(pathfinder.fetch("notice"))
    assert_includes notice, "2019 The Pathfinder Project Developers"
    assert_includes notice, "2020 The Pathfinder Project Developers"
    assert_raises(Errno::ENOENT) { NativeNotices.verified_text("0" * 64) }
    assert_raises(RuntimeError) { NativeNotices.verified_text("../unexpected") }
  end

  # allium:GPUI/NativeCoverage
  def test_every_native_demo_loads_and_refreshes_as_a_headless_consumer
    assert_equal SAMPLES.keys.map(&:to_s).sort,
                 Dir[File.join(__dir__, "../examples/native_*.rb")].map { |path| File.basename(path, ".rb").delete_prefix("native_") }.sort
    SAMPLES.each do |name, expected|
      app = GPUI::Testing::Driver.load(File.join(__dir__, "../examples/native_#{name}.rb"))
      2.times do
        frame = JSON.parse(app.snapshot)
        assert_equal "root", frame["kind"]
        assert_empty expected - visit(frame), name.to_s
        app.refresh
      end
    ensure
      app&.close
    end
  end

  # allium:GPUI/ElementMedia
  # allium:GPUI/Viewport
  # allium:GPUI/VariableList
  # allium:GPUI/UniformRows
  def test_failed_window_releases_all_native_owners_and_does_not_steal_live_handles
    view = GPUI::ScrollHandle.new
    list = GPUI::ListState.new(count: 3)
    uniform = GPUI::UniformListScrollHandle.new
    images = GPUI::ImageStore.new
    controls = lambda do |ui|
      ui.scroll(height: 32, handle: view) { |v| v.text("Alpha") }
      ui.list(height: 64, state: list) { |row, i| row.text(i.to_s) }
      ui.uniform_list(count: 3, track_scroll: uniform, height: 32) { |row, i| row.text(i.to_s) }
      ui.image_cache(:items, store: images) { |scope| scope.text("Images") }
    end
    failed = GPUI::Session.new(on_open: -> { raise "failed to mount" }, &controls)
    failed.snapshot
    assert_equal "failed to mount", assert_raises(RuntimeError) { failed.start }.message
    active = GPUI::Session.new(&controls)
    active.snapshot
    active.start
    conflict = GPUI::Session.new(&controls)
    assert_raises(ArgumentError, RuntimeError) do
      conflict.snapshot
      conflict.start
    end
    conflict.close
    list.splice(1...2, 2)
    view.scroll_to_bottom
    uniform.scroll_to_item(1, strict: true)
    images.clear
    assert_equal 4, list.item_count
    assert_includes active.snapshot, "Alpha"
    active.close
    again = GPUI::Session.new(&controls)
    again.snapshot
    again.start
    assert_includes again.snapshot, "Images"
  ensure
    [again, conflict, active, failed].compact.each(&:close)
  end

  # allium:GPUI/EventRouting
  # allium:GPUI/AccessibleControls
  # allium:GPUI/MotionLayout
  # allium:GPUI/TextLayout
  def test_late_callbacks_do_not_reach_replacement_children
    stale = []
    visible = true
    session = GPUI::Session.new do |ui|
      next ui.text("Replacement") unless visible

      ui.event_scope(key: :row, bubble: [:press], on_event: ->(_) { stale << :press }) { |row| row.text("Item") }
      ui.measured_canvas(prepaint: ->(_) { stale << :measure }) { stale << :paint }
      ui.accessible(GPUI::Accessibility.node(:group, label: "Details")) { |child| child.text("Title") }
      ui.text_layout("Aé", id: "label", indices: [1, 3]) { stale << :text }
    end
    scope, canvas, accessible, text = JSON.parse(session.snapshot).fetch("children")
    assert_equal "accessible", accessible.fetch("kind")
    visible = false
    assert_includes session.snapshot, "Replacement"
    assert_equal 0, session.route_event(scope.fetch("id"), "bubble", "press", "{}")
    assert_nil session.canvas_prepaint(canvas["hook"], canvas["generation"], [0, 1, 20, 10])
    session.report_text(text.fetch("id"), text.fetch("request"), "stale")
    assert_empty stale
  ensure
    session&.close
  end

  def test_archived_metadata_and_altered_attribution_are_tied_to_the_crate_offline
    key = "pathfinder_geometry 0.5.1"
    pin = NativeNotices::SOURCES.fetch(key)
    package = pin.merge("name" => "pathfinder_geometry", "version" => "0.5.1")
    Dir.mktmpdir do |dir|
      vcs = File.join(dir, ".cargo_vcs_info.json")
      File.write(vcs, JSON.generate(git: { sha1: pin.fetch("commit") }))
      files = NativeNotices.pinned_files(dir, package, pin)
      assert_equal files, NativeNotices.pinned_files(dir, package, pin)
      assert_includes files.fetch("NOTICE-provenance"), NativeNotices.locked_checksum(key)
      assert_includes files.fetch("NOTICE-upstream"), "The Pathfinder Project Developers"
      File.write(vcs, JSON.generate(git: { sha1: "0" * 40 }))
      assert_raises(RuntimeError) { NativeNotices.pinned_files(dir, package, pin) }
      error = assert_raises(RuntimeError) { NativeNotices.locked_checksum("pathfinder_geometry 0.0.0") }
      assert_match(/unresolved lock entry/, error.message)
    end
  end

  def test_local_image_svg_and_independent_cache_scopes_recover_from_invalid_fit
    path = File.expand_path("../examples/gpui/media/ridge-01.png", __dir__)
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.image(path, fit: :invalid) } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.image("https://invalid.example/a.png") } }
    session = GPUI::Session.new do |ui|
      ui.image_cache(:one, capacity: 1) { |cache| cache.img(path, fallback: "Retry") }
      ui.image_cache(:two, capacity: 2) { |cache| cache.image_bytes(File.binread(path), fit: :cover) }
      ui.svg_data('<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><rect width="4" height="4"/></svg>')
    end
    one, two, svg = JSON.parse(session.snapshot).fetch("children")
    assert_equal [1, 2], [one["capacity"], two["capacity"]]
    assert_equal "Retry", one.dig("child", "children", 0, "fallback")
    assert_equal "cover", two.dig("child", "children", 0, "fit")
    assert_equal "svg", svg.fetch("kind")
  ensure
    session&.close
  end

  def test_per_edge_placement_keyframes_repeat_and_sequence_retarget_reject_invalid_samples
    calls = 0
    assert_raises(ArgumentError) { GPUI::Animation.sample(count: 258) { calls += 1; 0 } }
    assert_equal 0, calls
    target = 0
    frames = [GPUI.style(opacity: 0), GPUI.style(opacity: 1)]
    timing = GPUI::Animation.new(duration_ms: 30).repeat
    session = GPUI::Session.new do |ui|
      ui.deferred(priority: 4) do |layer|
        layer.anchored(fit: :snap, margin: [2, 3, 5, 7]) { |box| box.text("Notice") }
      end
      ui.with_spring(key: "fade", target:, frames:) { |box| box.text("Preview") }
      ui.with_animation(key: "loop", animation: timing, from: frames.first, to: frames.last) { |box| box.text("Loop") }
    end
    layer, spring, looped = JSON.parse(session.snapshot).fetch("children")
    assert_equal [2, 3, 5, 7], layer.dig("child", "margin")
    assert_equal 0, spring.dig("plan", "target")
    assert_includes looped.to_s, "repeat"
    target = 1
    assert_equal 1, JSON.parse(session.snapshot).dig("children", 1, "plan", "target")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.deferred(priority: 65_536) {} } }
  ensure
    session&.close
  end

  def test_nested_event_phases_reject_bad_handlers_and_retire_stale_owners
    assert_raises(TypeError) { GPUI.build { |ui| ui.event_scope(key: :bad, bubble: [:press], on_event: nil) {} } }
    received = []
    active = true
    session = GPUI::Session.new do |ui|
      next ui.text("Retired") unless active

      ui.event_scope(key: :outer, capture: [:press, :release], on_event: ->(e) { received << e.kind; e.stop_propagation }) do |box|
        box.event_scope(key: :inner, bubble: [:press], on_event: ->(e) { received << e.phase; e.prevent_default }) { |leaf| leaf.text("Item") }
      end
    end
    outer = JSON.parse(session.snapshot).fetch("children").first
    inner = outer.fetch("child").fetch("children").first
    assert_equal 1, session.route_event(outer.fetch("id"), "capture", "release", "{}")
    assert_equal 2, session.route_event(inner.fetch("id"), "bubble", "press", "{}")
    active = false
    session.snapshot
    assert_equal 0, session.route_event(inner.fetch("id"), "bubble", "press", "stale")
    assert_equal [:release, :bubble], received
  ensure
    session&.close
  end

  def test_named_roles_and_rich_tips_on_redraw_reject_invalid_aria_and_timing
    assert_raises(ArgumentError) { GPUI::Accessibility.node(:not_a_role) }
    assert_raises(ArgumentError) { GPUI.tooltip(description: "Slow", delay_ms: 60_001) { |tip| tip.text("Wait") } }
    hint = GPUI.tooltip(description: "More", delay_ms: 5) { |tip| tip.text("Details") }
    disabled = false
    session = GPUI::Session.new do |ui|
      node = GPUI::Accessibility.node(:slider, disabled:, actions: { set_value: ->(_) { flunk "retired callback" } })
      ui.accessible(node) { |item| item.text("Speed") }
      ui.button("Help", tooltip: hint) {}
    end
    slider, help = JSON.parse(session.snapshot).fetch("children")
    assert_equal 5, help.dig("tooltip", "delay_ms")
    action = slider.fetch("a11y").fetch("actions").fetch("set_value")
    disabled = true
    assert JSON.parse(session.snapshot).dig("children", 0, "a11y", "disabled")
    assert_nil session.accessibility_action(action, "0")
  ensure
    session&.close
  end

  def test_indexed_positions_anchors_and_scroll_revision_are_isolated_from_invalid_offsets
    left, right = GPUI::ScrollHandle.new, GPUI::ScrollHandle.new
    assert_raises(ArgumentError) { left.set_offset(x: 0, y: 16_777_217) }
    left.scroll_to_item(0)
    anchor = right.anchor
    anchor.scroll_to
    session = GPUI::Session.new do |ui|
      ui.scroll(height: 40, handle: left) { |box| box.text("Index") }
      ui.scroll(height: 40, handle: right) { |box| box.scroll_anchor(anchor) { |leaf| leaf.text("Anchor") } }
    end
    a, b = JSON.parse(session.snapshot).fetch("children").map { |box| box.fetch("tracking") }
    refute_equal a.fetch("owner"), b.fetch("owner")
    assert_equal 0, a.dig("command", "index")
    assert_equal "anchor", b.dig("command", "op")
    assert_equal a.fetch("revision"), JSON.parse(session.snapshot).dig("children", 0, "tracking", "revision")
  ensure
    session&.close
  end

  def test_visible_item_count_changes_on_row_splices_and_tail_resize_and_rejects_invalid_index
    state = GPUI::ListState.new(count: 4)
    session = GPUI::Session.new { |ui| ui.list(state:, height: 48) { |row, index| row.text(index.to_s) } }
    assert_equal 4, JSON.parse(session.snapshot).dig("children", 0, "count")
    session.start
    state.splice(1...3, 4)
    assert_equal 6, state.item_count
    assert_raises(IndexError) { state.scroll_to_reveal_item(6) }
    state.scroll_to_end
    assert_equal 6, JSON.parse(session.snapshot).dig("children", 0, "count")
    state.reset(3)
    assert_equal 3, JSON.parse(session.snapshot).dig("children", 0, "count")
  ensure
    session&.close
  end

  def test_width_flipped_options_and_decoration_viewport_use_strict_and_relaxed_navigation
    handle = GPUI::UniformListScrollHandle.new
    assert_raises(TypeError) { handle.scroll_to_item(3, strict: 1) }
    handle.scroll_to_item(3, strict: true)
    overlays = 0
    decoration = GPUI::UniformListDecoration.overlay { |ui, view| overlays += 1; ui.text(view.first.to_s) }
    session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 12, width_from_item: 6, y_flipped: true, height: 60,
                      track_scroll: handle, decoration:) { |row, i| row.text(i.to_s) }
    end
    options = JSON.parse(session.snapshot).dig("children", 0, "uniform")
    assert_equal [6, true], options.values_at("width_from_item", "y_flipped")
    assert options.dig("command", "strict")
    handle.scroll_to_item(6)
    assert_equal false, JSON.parse(session.snapshot).dig("children", 0, "uniform", "command", "strict")
    assert_equal 0, overlays, "prepaint needs a real viewport"
  ensure
    session&.close
  end

  def test_unicode_layout_multiple_spans_resize_and_independent_hover_link_targets
    [1, 3].each do |invalid|
      error = assert_raises(ArgumentError) { GPUI.build { |ui| ui.text_layout("é", id: "split", indices: [invalid]) {} } }
      assert_match(/invalid UTF-8 byte index/, error.message)
    end
    cluster = assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.text_layout("e\u0301", id: "cluster", indices: [1]) {} }
    end
    assert_match(/splits a grapheme/, cluster.message)
    seen = []
    session = GPUI::Session.new(on_resize: ->(_w, _h) {}) do |ui|
      ui.rich_text_layout(id: "mixed", indices: [0, 2, 5], on_layout: ->(_) { flunk "stale measurement" }) do |line|
        line.span("é", weight: :bold)
        line.span("한")
      end
      ui.interactive_text do |line|
        line.link("Open", on_hover: ->(hover) { seen << hover }) { seen << :open }
      end
    end
    layout, link = JSON.parse(session.snapshot).fetch("children")
    session.start
    assert session.resize(710, 380)
    refute_equal layout.fetch("request"), JSON.parse(session.snapshot).dig("children", 0, "request")
    assert_nil session.report_text("mixed", layout.fetch("request"), "stale")
    refute_equal link.dig("links", 0, "id"), link.dig("links", 0, "enter")
    assert_empty seen
  ensure
    session&.close
  end

  def test_all_public_names_and_missing_links_in_a_headless_gem_consumer_outside_checkout
    files = Dir.chdir(File.expand_path("..", __dir__)) { Gem::Specification.load("gpui.gemspec").files }
    Dir.mktmpdir do |root|
      files.grep(%r{\A(?:sig/.+\.rbs|docs/element-(?:methods|crate)\.md)\z}).each do |name|
        FileUtils.mkdir_p(File.dirname(File.join(root, name)))
        FileUtils.cp(File.expand_path("../#{name}", __dir__), File.join(root, name))
      end
      guide = File.join(root, "docs/element-methods.md")
      assert_equal 280, GPUI::ElementGuide.read(guide).size
      assert_equal 34, GPUI::ElementGuide.read(File.join(root, "docs/element-crate.md")).size
      File.unlink(File.join(root, "sig/scroll_handle.rbs"))
      assert_match(/missing RBS link/, assert_raises(ArgumentError) { GPUI::ElementGuide.read(guide) }.message)
    end
  end

  def test_bounded_drawing_order_excludes_duplicate_missing_and_out_of_range_children
    order = [2, 0, 1]
    session = GPUI::Session.new do |ui|
      ui.div(prepaint_order: ->(_count) { order }) { |box| 3.times { |i| box.text(i.to_s) } }
    end
    frame = JSON.parse(session.snapshot).fetch("children").first
    key = frame.values_at("hook", "generation")
    assert_equal [2, 0, 1], session.layer_order(*key)
    [[1, 0, 1], [2, 0], [-1, 0, 1], [3, 1, 0]].each do |bad|
      order.replace(bad)
      assert_raises(ArgumentError) { session.layer_order(*key) }
    end
    session.snapshot
    assert_nil session.layer_order(*key)
  ensure
    session&.close
  end

  def test_full_check_cannot_drop_the_new_native_suites
    check = File.read(File.join(__dir__, "../script/check.rb"))
    assert_includes check, 'Dir["test/platform/{native,surface}_*.rb"]'
    %w[geometry grid brush card path caption].each do |area|
      assert File.file?(File.join(__dir__, "platform", "surface_#{area}.rb")), "missing #{area} platform suite"
    end
    assert_includes check, 'test/native_demos.rb'
    assert_includes check, 'test/platform/native_examples.rb'
  end
end
