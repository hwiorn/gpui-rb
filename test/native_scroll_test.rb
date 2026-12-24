# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

# allium:GPUI/Viewport
class NativeScrollTest < Minitest::Test
  def setup
    @handle = GPUI::ScrollHandle.new
  end

  def teardown
    @session&.close
  end

  def mount(**options, &block)
    @session = GPUI::Session.new do |ui|
      ui.scroll(height: 40, handle: @handle, **options) do |pane|
        block ? block.call(pane) : 3.times { |i| pane.text("Item #{i}") }
      end
    end
    frame = current
    @session.start
    frame
  end

  def current
    JSON.parse(@session.snapshot).fetch("children").first
  end

  # Protocol fixture only. Native measurements are exercised in test/platform/native_scroll.rb.
  def report(mount, **changes)
    data = { offset: [0, -16.5], max_offset: [0, 32], bounds: [12, 8, 100, 40],
             logical_scroll_top: [0, -16.5], logical_scroll_bottom: [2, 15.5],
             items: [[12, 8, 100, 24], [12, 32, 100, 24], [12, 56, 100, 24]] }
    @session.scroll_snapshot(mount.fetch("owner"), mount.fetch("revision"), JSON.generate(data.merge(changes)))
  end

  def test_no_geometry_is_inferred_by_building_and_plain_scroll_is_unchanged
    node = mount(restrict_scroll_to_axis: true)
    assert_equal "scroll", node.fetch("kind")
    assert node.fetch("restrict_scroll_to_axis")
    assert_nil @handle.snapshot
    %i[offset max_offset bounds logical_scroll_top logical_scroll_bottom top_item bottom_item children_count].each do |name|
      assert_nil @handle.public_send(name), name.to_s
    end
    assert_nil @handle.bounds_for_item(0)
    plain = GPUI::Testing::Driver.new do |ui|
      ui.scroll(height: 26) {}
      ui.scroll(height: 26, axis: :horizontal, restrict_scroll_to_axis: true) {}
    end
    normal, restricted = JSON.parse(plain.snapshot).fetch("children")
    refute normal.key?("tracking")
    refute normal.key?("restrict_scroll_to_axis")
    refute restricted.key?("tracking")
    assert restricted.fetch("restrict_scroll_to_axis")
    assert_equal "horizontal", restricted.fetch("axis")
  ensure
    plain&.close
  end

  def test_callback_and_queries_receive_only_immutable_native_observations
    calls = []
    mount = mount(on_scroll: ->(snapshot) { calls << snapshot }).fetch("tracking")
    report(mount)
    report(mount)
    assert_equal [@handle.snapshot], calls
    assert_instance_of GPUI::ScrollSnapshot, calls.first
    assert_equal [0, -16.5], @handle.offset
    assert_equal [0, 32], @handle.max_offset
    assert_equal [12, 8, 100, 40], @handle.bounds
    assert_equal [0, -16.5], @handle.logical_scroll_top
    assert_equal [2, 15.5], @handle.logical_scroll_bottom
    assert_equal 0, @handle.top_item
    assert_equal 2, @handle.bottom_item
    assert_equal 3, @handle.children_count
    assert_equal [12, 32, 100, 24], @handle.bounds_for_item(1)
    assert_nil @handle.bounds_for_item(3)
    assert_nil @handle.bounds_for_item(-1)
    assert_raises(TypeError) { @handle.bounds_for_item(1.0) }
    assert_predicate @handle.snapshot, :frozen?
    assert_predicate @handle.bounds, :frozen?
    assert_predicate @handle.bounds_for_item(1), :frozen?
    assert_predicate @handle.snapshot.items, :frozen?
    assert_predicate @handle.offset, :frozen?
    @session.close
    assert_nil @handle.snapshot
    assert_nil report(mount)
  end

  def test_reactive_commands_repeat_with_a_new_revision_and_ignore_stale_reports
    @handle.scroll_to_item(2)
    first = mount.fetch("tracking")
    assert_equal({ "op" => "item", "index" => 2 }, first.fetch("command"))
    @handle.scroll_to_item(2)
    second = JSON.parse(@session.poll).dig("patch", 0, 1, "tracking")
    assert_equal first.fetch("owner"), second.fetch("owner")
    assert_operator second.fetch("revision"), :>, first.fetch("revision")
    assert_nil report(first)
    assert_nil @handle.snapshot
    report(second)
    refute_nil @handle.snapshot
    @handle.set_offset(x: 0, y: -45.25)
    assert_equal({ "op" => "offset", "x" => 0, "y" => -45.25 }, current.dig("tracking", "command"))
    @handle.scroll_to_top_of_item(1)
    assert_equal({ "op" => "top", "index" => 1 }, current.dig("tracking", "command"))
    @handle.scroll_to_bottom
    assert_equal({ "op" => "bottom" }, current.dig("tracking", "command"))
  end

  def test_anchor_targets_a_descendant_not_the_direct_item_index
    anchor = GPUI::ScrollAnchor.for_handle(@handle)
    assert_same @handle, anchor.handle
    anchor.scroll_to
    box = mount do |pane|
      pane.text("Intro")
      pane.column do |column|
        column.text("Body")
        column.scroll_anchor(anchor) { |inner| inner.button("Deep") {} }
      end
    end
    marker = box.dig("children", 1, "children", 1)
    assert_equal "scroll_anchor", marker.fetch("kind")
    assert_equal box.dig("tracking", "owner"), marker.fetch("owner")
    assert_equal({ "op" => "anchor", "id" => marker.fetch("id") }, box.dig("tracking", "command"))
    assert_equal "Deep", marker.dig("children", 0, "label")
  end

  def test_duplicate_and_misplaced_bindings_are_rejected_before_native_render
    marker = @handle.anchor
    other = GPUI::ScrollHandle.new
    assert_raises(ArgumentError) do
      GPUI::Session.new { |ui| 2.times { ui.scroll(height: 50, handle: @handle) {} } }.snapshot
    end
    assert_raises(ArgumentError) do
      GPUI::Session.new { |ui| ui.scroll_anchor(marker) { |b| b.text("Orphan") } }.snapshot
    end
    assert_raises(ArgumentError) do
      GPUI::Session.new do |ui|
        ui.scroll(height: 10, handle: other) { |d| d.scroll_anchor(marker) { |b| b.text("Wrong") } }
      end.snapshot
    end
    assert_raises(ArgumentError) do
      mount { |pane| 2.times { pane.scroll_anchor(marker) { |d| d.text("Duplicate") } } }
    end
    assert_raises(ArgumentError) do
      mount { |pane| pane.scroll(height: 10) { |d| d.scroll_anchor(marker) { |b| b.text("Hidden") } } }
    end
    marker.scroll_to
    assert_raises(ArgumentError) { mount }
  end

  def test_one_window_at_a_time_and_replacement_cannot_receive_retired_measurements
    visible = true
    render = lambda do |ui|
      ui.scroll(height: 40, handle: @handle) { |s| 3.times { |i| s.text(i.to_s) } } if visible
    end
    @session = GPUI::Session.new(&render)
    first = current.fetch("tracking")
    @session.start
    report(first)
    second = GPUI::Session.new(&render)
    assert_raises(ArgumentError) do
      second.snapshot
      second.start
    end
    second.close
    refute_nil @handle.snapshot
    visible = false
    @session.snapshot
    assert_nil @handle.snapshot
    visible = true
    remount = current.fetch("tracking")
    refute_equal first.fetch("owner"), remount.fetch("owner")
    assert_nil report(first)
    assert_nil @handle.snapshot
    @session.close
    recycled = GPUI::Testing::Driver.new(&render)
    assert_includes recycled.snapshot, '"tracking"'
  ensure
    recycled&.close
    second&.close
  end

  def test_handle_cannot_be_shallow_copied_or_accept_an_untyped_index_before_measurement
    assert_raises(TypeError) { @handle.dup }
    assert_raises(TypeError) { @handle.clone }
    assert_raises(TypeError) { @handle.bounds_for_item("1") }
    refute_respond_to GPUI::ScrollSnapshot, :decode
  end

  def test_empty_viewport_and_changed_axis_do_not_keep_old_native_state
    count = 3
    axis = :vertical
    @session = GPUI::Session.new do |ui|
      ui.scroll(height: 40, axis:, handle: @handle) { |pane| count.times { |i| pane.text(i.to_s) } }
    end
    first = current.fetch("tracking")
    @session.start
    report(first)
    count = 0
    empty = current.fetch("tracking")
    refute_equal first.fetch("owner"), empty.fetch("owner")
    assert_nil @handle.snapshot
    report(empty, offset: [0, 0], max_offset: [0, 0], logical_scroll_top: [0, 0], logical_scroll_bottom: [0, 0], items: [])
    assert_equal 0, @handle.children_count
    axis = :horizontal
    refute_equal empty.fetch("owner"), current.dig("tracking", "owner")
    assert_nil @handle.snapshot
  end

  def test_invalid_types_axes_and_offsets_are_rejected
    assert_raises(TypeError) { GPUI::ScrollAnchor.for_handle("not a handle") }
    assert_raises(TypeError) { GPUI.build { |ui| ui.scroll(height: 50, handle: 1) {} } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.scroll(height: 50, restrict_scroll_to_axis: 1) {} } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.scroll(height: 50, handle: @handle, on_scroll: :bad) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.scroll(height: 50, on_scroll: ->(_) {}) {} } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.scroll_anchor(@handle) { |d| d.text("Bad") } } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.scroll_anchor(@handle.anchor) {} } }
    assert_raises(TypeError) { @handle.scroll_to_item(2.5) }
    assert_raises(IndexError) { @handle.scroll_to_top_of_item(-1) }
    assert_raises(TypeError) { @handle.set_offset(x: "x", y: 0) }
    [Float::INFINITY, Float::NAN, 16_777_217].each do |number|
      assert_raises(ArgumentError) { @handle.set_offset(x: 0, y: number) }
    end
    @handle.scroll_to_item(3)
    assert_raises(IndexError) { mount }
    @handle.set_offset(x: -20, y: 0)
    assert_raises(ArgumentError) { mount(axis: :vertical) }
    @handle.scroll_to_bottom
    assert_raises(ArgumentError) { mount(axis: :horizontal) }
  end

  def test_malformed_or_wrong_size_measurements_never_become_observable
    tracking = mount.fetch("tracking")
    [{ items: [] }, { offset: [0] }, { max_offset: ["0", 2] }, { bounds: [0, 0, 20, -4] },
     { logical_scroll_top: [3, 0] }, { logical_scroll_bottom: [2, false] }].each do |change|
      assert_raises(ArgumentError) { report(tracking, **change) }
    end
    assert_nil @handle.snapshot
  end

  def test_example_wires_real_commands_without_claiming_simulated_measurements
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/native_scroll.rb", __dir__))
    assert app.text?("Waiting for measured bounds")
    app.press("End")
    assert_includes app.snapshot, '"op":"bottom"'
    app.press("Chapter 4")
    assert_includes app.snapshot, '"op":"anchor"'
    app.press("Start")
    assert_includes app.snapshot, '"op":"offset"'
  ensure
    app&.close
  end
end
