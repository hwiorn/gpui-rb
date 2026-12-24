# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeListTest < Minitest::Test
  def teardown
    @sessions&.each(&:close)
  end

  def session(&block)
    (@sessions ||= []) << GPUI::Session.new(&block)
    @sessions.last
  end

  def render(state, **options)
    session { |ui| ui.list(state:, **options) { |row, index| row.text(index.to_s) } }
  end

  def node(s)
    JSON.parse(s.snapshot).fetch("children").first
  end

  # allium:GPUI/VariableList
  def test_initial_configuration_and_laziness_are_preserved
    state = GPUI::ListState.new(count: 100_000, alignment: :bottom, overdraw: 160)
    state.with_uniform_item_height(28)
    state.set_follow_mode(:tail)
    refute state.measured?
    assert_nil state.logical_scroll_top
    assert_nil state.viewport_bounds
    assert_nil state.bounds_for_item(99_999)
    assert_nil state.is_scrolled_to_end
    assert_equal 100_000, state.item_count
    s = render(state, height: 288, sizing: :infer)
    list = node(s)
    assert_equal [100_000, "bottom", 288], list.values_at("count", "alignment", "height")
    config = list.fetch("variable")
    assert_equal [160, "infer", [99_999]], config.values_at("overdraw", "sizing", "observe")
    assert_equal %w[with_uniform_item_height set_follow_mode], config.fetch("commands").map { |cmd| cmd["kind"] }
    assert_operator s.snapshot.bytesize, :<, 1_000
    assert_nil state.measured_item_count
  end

  def test_mutations_change_count_once_and_remain_pending_until_acknowledged
    state = GPUI::ListState.new(count: 8)
    s = render(state)
    initial = node(s)
    s.start
    state.splice(2...4, 3)
    state.splice_focusable(6..7, [true, false, true])
    state.remeasure_items(1..3)
    state.scroll_to(2, offset: 5)
    state.scroll_to_reveal_item(8)
    assert_equal 10, state.item_count
    assert s.busy?
    next_node = JSON.parse(s.poll).fetch("patch").first.last
    assert_equal 10, next_node["count"]
    wire = next_node.fetch("variable")
    assert_equal %w[splice splice_focusable remeasure_items scroll_to scroll_to_reveal_item],
                 wire.fetch("commands").map { |cmd| cmd["kind"] }
    assert_equal 8, wire["base_count"]
    assert_equal wire, node(s)["variable"]
    assert_equal initial["owner"], next_node["owner"]
  end

  def test_bounds_are_from_actual_reports_stale_generations_never_overwrite
    state = GPUI::ListState.new(count: 6)
    s = session do |ui|
      ui.list(state:) { |row, i| row.text(i.to_s) }
      ui.text(state.is_following_tail.to_s)
    end
    state.scroll_to_end
    old = node(s)
    current = node(s)
    s.start
    report = JSON.generate(ack: 1, count: 6, top: [2, 4.5], viewport: [20, 11, 220, 120],
                           at_end: true, following: true, dragging: false, offset: [0, -48.5], max: [0, 48.5],
                           items: [[0, nil, true, false], [2, [20, 6.5, 220, 28], false, false]])
    s.list_report(0, old["generation"], report)
    refute state.measured?
    assert s.list_report(0, current["generation"], report), "wake the native group for a changed subscription"
    assert s.busy?
    assert state.measured?
    assert_equal 6, state.measured_item_count
    assert_equal 2, state.logical_scroll_top.item_ix
    assert_equal 4.5, state.logical_scroll_top.offset_in_item
    assert_equal 28, state.bounds_for_item(2).height
    assert state.item_is_above_viewport(0)
    refute state.item_is_below_viewport(2)
    assert state.is_following_tail
    assert state.is_scrolled_to_end
    refute state.is_scrollbar_dragging
    assert_equal 120, state.viewport_bounds.height
    assert_equal 48.5, state.max_offset_for_scrollbar.y
    assert_equal(-48.5, state.scroll_px_offset_for_scrollbar.y)
    update = node(s)
    assert_empty update.dig("variable", "commands")
    refute s.list_report(0, update["generation"], report)
    refute s.busy?, "unchanged observations must not cause a render loop"
    s.close
    refute state.measured?
    s.list_report(0, update["generation"], report)
    refute state.measured?
  end

  def test_full_command_sequence_validation
    state = GPUI::ListState.new(count: 2).measure_all
    state.reset_with_uniform_height(10, 20)
    state.reset(6)
    state.remeasure
    state.scroll_by(-12.5)
    state.scrollbar_drag_started
    state.set_offset_from_scrollbar(0, -32)
    state.scrollbar_drag_ended
    state.pause_following_tail
    commands = node(render(state)).dig("variable", "commands")
    assert_equal %w[measure_all reset_with_uniform_height reset remeasure scroll_by scrollbar_drag_started
                    set_offset_from_scrollbar scrollbar_drag_ended pause_following_tail],
                 commands.map { |command| command["kind"] }
    assert_raises(IndexError) { state.scroll_to(7) }
    assert_raises(IndexError) { state.remeasure_items(0..6) }
    assert_raises(IndexError) { state.splice(4...2, 1) }
    assert_raises(ArgumentError) { state.splice_focusable(1...1, [nil]) }
    assert_raises(ArgumentError) { state.reset(100_001) }
    assert_raises(ArgumentError) { state.set_follow_mode(:bottom) }
    assert_raises(ArgumentError) { state.scroll_by(Float::INFINITY) }
    assert_raises(ArgumentError) { state.scroll_to(1, offset: -1) }
    assert_equal 6, state.item_count
  end

  def test_duplicate_mount_closed_owner_and_unmount
    state = GPUI::ListState.new(count: 10)
    visible = GPUI.state(true)
    first = session do |ui|
      ui.list(state:) { |row, i| row.text(i.to_s) } if visible.value
    end
    node(first)
    second = render(state)
    assert_raises(ArgumentError) { node(second) }
    visible.value = false
    first.snapshot
    assert_equal 10, node(second)["count"]
    second.close
    duplicate = session do |ui|
      2.times { ui.list(state:) { |row, i| row.text(i.to_s) } }
    end
    assert_raises(ArgumentError) { duplicate.snapshot }
  end

  def test_callbacks_are_generation_safe_and_preserve_state_tracking
    state = GPUI::ListState.new(count: 10)
    events = []
    ready = GPUI.state(false)
    state.set_scroll_handler { |event| events << event }
    state.set_item_measurement_readiness { |i| i > 0 || ready.value }
    s = render(state)
    generation = node(s).fetch("generation")
    s.start
    refute s.list_item_ready(0, generation, 0)
    assert s.list_item_ready(0, generation, 1)
    ready.value = true
    assert s.busy?
    s.list_scroll(0, generation, 3, 7, true, false)
    s.list_scroll(0, generation, 0, 2, false, true)
    assert_equal 1, events.size
    assert_equal 3...7, events.first.visible_range
    assert_equal 10, events.first.count
    assert events.first.is_scrolled
    refute events.first.is_following_tail
  end

  def test_invalid_settings_and_commands_during_render_fail_without_mutating
    assert_raises(ArgumentError) { GPUI::ListState.new(count: 100_001) }
    assert_raises(ArgumentError) { GPUI::ListState.new(count: 5, overdraw: -1) }
    assert_raises(ArgumentError) { GPUI::ListState.new(count: 100_000).measure_all.splice(0...0, 1) }
    state = GPUI::ListState.new(count: 4)
    assert_raises(ArgumentError) { node(render(state, count: 3)) }
    assert_raises(ArgumentError) { node(render(state, sizing: :fixed)) }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.list(count: 1, alignment: false) {} } }
    assert_raises(RuntimeError) { session { |_| state.splice(0...1, 0) }.snapshot }
    assert_equal 4, state.item_count
  end

  def test_a_new_state_at_the_same_source_does_not_inherit_the_old_window_focus
    state = GPUI::ListState.new(count: 1)
    s = session { |ui| ui.list(state:, focus_key: :inbox) { |row, _| row.button("Read") {} } }
    first = node(s)
    old = JSON.parse(s.list_items(0, first["generation"], 0, 1)).first
    state = GPUI::ListState.new(count: 1)
    second = node(s)
    fresh = JSON.parse(s.list_items(0, second["generation"], 0, 1)).first
    refute_equal first["owner"], second["owner"]
    refute_equal old["focus_key"], fresh["focus_key"]
  end

  def test_feed_example_mutates_the_same_lazy_viewport
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/native_list.rb", __dir__))
    assert app.text?("40 entries")
    app.press("Append five")
    assert app.text?("45 entries")
    app.list_item(44)
    assert app.text?("Entry 45")
    app.press("Reset")
    assert app.text?("40 entries")
    assert_raises(IndexError) { app.list_item(44) }
  ensure
    app&.close
  end
end
