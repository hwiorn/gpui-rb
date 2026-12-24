# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeListPlatformTest < Minitest::Test
  def drive(keys: %w[tab], wheel: nil, probe: nil, &render)
    original = GPUI.method(:native_run)
    observed = nil
    GPUI.define_singleton_method(:native_run) do |frames|
      wheel ? test_wheel_keys(frames, 82, 56, wheel, keys) : test_keys(frames, keys)
      observed = probe.call if probe
    end
    GPUI.run(&render)
    observed
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/VariableList
  def test_measurements_are_read_from_gpui_and_retire_on_close
    state = GPUI::ListState.new(count: 100, overdraw: 64).with_uniform_item_height(32)
    state.scroll_to(15, offset: 4)
    state.item_is_above_viewport(0)
    state.item_is_below_viewport(20)
    probe = lambda do
      [state.measured_item_count, state.logical_scroll_top, state.viewport_bounds,
       state.bounds_for_item(15), state.item_is_above_viewport(0), state.item_is_below_viewport(20),
       state.scroll_px_offset_for_scrollbar, state.max_offset_for_scrollbar]
    end
    count, top, viewport, row, above, below, offset, maximum = drive(probe:) do |ui|
      ui.list(state:, width: 250, height: 128) do |item, i|
        item.row(style: GPUI.style(height: 32)) { |line| line.text(i.to_s) }
      end
    end
    assert_equal 100, count
    assert_equal 15, top.item_ix
    assert_in_delta 4, top.offset_in_item
    assert_operator viewport.width, :>, 0
    assert_in_delta 32, row.height
    assert above
    assert below
    assert_operator offset.y, :<, 0
    assert_operator maximum.y, :>, viewport.height
    refute state.measured?
  end

  def test_splices_restore_scrollbar_and_tail_commands_only_once
    state = GPUI::ListState.new(count: 12).measure_all
    state.set_follow_mode(:tail)
    steps = []
    probe = -> { [state.measured_item_count, state.is_following_tail, state.is_scrollbar_dragging] }
    result = drive(keys: %w[tab enter enter enter tab], probe:) do |ui|
      ui.list(state:, height: 96) do |row, index|
        row.row(style: GPUI.style(height: 24)) { |line| line.text(index.to_s) }
      end
      ui.button("Update") do
        steps << probe.call
        case steps.size
        when 1
          state.splice(12...12, 5)
          state.splice_focusable(0...1, [true, false])
          state.scrollbar_drag_started
        when 2
          state.scrollbar_drag_ended
          state.set_follow_mode(:normal)
          state.scroll_to(0)
          state.remeasure_items(1...3)
        when 3
          state.reset_with_uniform_height(9, 24)
          state.scroll_by(24)
          state.scroll_to_reveal_item(5)
          state.scroll_to_end
          state.set_follow_mode(:tail)
        end
      end
    end
    assert_equal [[12, true, false], [18, true, true], [18, false, false]], steps
    assert_equal [9, true, false], result
  end

  def test_wheel_delivers_the_native_event_and_real_readiness_checks
    state = GPUI::ListState.new(count: 40).with_uniform_item_height(24)
    ready = []
    events = []
    state.set_item_measurement_readiness { |index| ready << index; true }
    state.set_scroll_handler { |event| events << event }
    drive(wheel: [-48, -48]) do |ui|
      ui.list(state:, height: 120) do |item, index|
        item.row(style: GPUI.style(height: 24)) { |row| row.text(index.to_s) }
      end
    end
    refute_empty ready
    assert_operator ready.uniq.size, :<, 40
    refute_empty events
    assert_equal 40, events.last.count
    assert events.last.is_scrolled
    assert_operator events.last.visible_range.begin, :>, 0
  end

  def test_original_readiness_exception_is_propagated
    error = RuntimeError.new("readiness failed")
    state = GPUI::ListState.new(count: 2)
    state.set_item_measurement_readiness { raise error }
    actual = assert_raises(RuntimeError) do
      drive { |ui| ui.list(state:, sizing: :infer) { |item, i| item.text(i.to_s) } }
    end
    assert_same error, actual
  end

  def test_scrollbar_offsets_are_applied_once_after_measurement
    state = GPUI::ListState.new(count: 48).with_uniform_item_height(24)
    probe = -> { [state.is_scrollbar_dragging, state.scroll_px_offset_for_scrollbar, state.logical_scroll_top] }
    dragging, offset, top = drive(keys: %w[tab enter tab], probe:) do |ui|
      ui.list(state:, height: 96) do |item, i|
        item.row(style: GPUI.style(height: 24)) { |line| line.text(i.to_s) }
      end
      ui.button("Drag") { state.scrollbar_drag_started.set_offset_from_scrollbar(0, -72) }
    end
    assert dragging
    assert_in_delta(-72, offset.y)
    assert_equal 3, top.item_ix
  end

  def test_focusable_splice_keeps_a_scrolled_out_button_mounted
    state = GPUI::ListState.new(count: 100).with_uniform_item_height(28)
    state.splice_focusable(0...1, [true])
    hits = []
    drive(keys: %w[tab enter enter]) do |ui|
      ui.list(state:, height: 112, item_key: ->(i) { i }) do |row, i|
        if i.zero?
          row.button("Jump") { hits << i; state.scroll_to(80) }
        else
          row.text("Item #{i}")
        end
      end
    end
    assert_equal [0, 0], hits
  end

  def test_native_state_validation_rejects_unsafe_ranges_before_layout
    state = GPUI::ListState.new(count: 2)
    session = GPUI::Session.new { |ui| ui.list(state:) { |item, i| item.text(i.to_s) } }
    frame = JSON.parse(session.snapshot)
    node = frame.fetch("children").first
    wire = node.fetch("variable")
    GPUI.send(:native_validate, JSON.generate(frame))
    [
      { "observe" => [2] }, { "overdraw" => 2_049 }, { "base_count" => 3 },
      { "commands" => [{ "kind" => "scroll_to", "index" => 2, "offset" => 0 }] },
      { "commands" => [{ "kind" => "remeasure_items", "first" => 2, "limit" => 1 }] }
    ].each do |invalid|
      node["variable"] = wire.merge(invalid)
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  ensure
    session&.close
  end

  def test_native_sizing_and_explicit_eager_measurement
    compact = GPUI::ListState.new(count: 2)
    eager = GPUI::ListState.new(count: 40, overdraw: 8).measure_all
    reads = []
    probe = -> { [compact.viewport_bounds, eager.viewport_bounds, eager.is_scrolled_to_end] }
    short, tall, at_end = drive(probe:) do |ui|
      ui.list(state: compact, height: 180, sizing: :infer) do |item, i|
        item.row(style: GPUI.style(height: 32)) { |row| row.text(i.to_s) }
      end
      ui.list(state: eager, height: 96) do |item, i|
        reads << i
        item.row(style: GPUI.style(height: 24)) { |row| row.text(i.to_s) }
      end
    end
    assert_in_delta 64, short.height
    assert_in_delta 96, tall.height
    assert_equal false, at_end
    assert_equal (0...40).to_a, reads.uniq.sort
  end

  def test_empty_list_can_reset_and_retry_provisional_measurements
    state = GPUI::ListState.new(count: 0)
    ready = GPUI.state(false)
    checks = []
    counts = []
    state.set_item_measurement_readiness { |_| checks << ready.value; ready.value }
    drive(keys: %w[tab enter enter tab]) do |ui|
      ui.list(state:, height: 96) { |item, i| item.text("Index #{i}") }
      ui.button("Load") do
        counts << state.measured_item_count
        if counts.length == 1
          state.reset(8)
        else
          ready.value = true
          state.remeasure
        end
      end
    end
    assert_equal [0, 8], counts
    assert_equal [false, true], checks.uniq
  end
end
