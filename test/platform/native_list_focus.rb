# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeListFocusPlatformTest < Minitest::Test
  def drive(keys: %w[tab], probe: nil, &render)
    original = GPUI.method(:native_run)
    observed = nil
    GPUI.define_singleton_method(:native_run) do |frames|
      test_keys(frames, keys)
      observed = probe.call if probe
    end
    GPUI.run(&render)
    observed
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/ScopeRows
  def test_thousands_of_variable_height_rows_and_more_than_128_offscreen_queries
    state = GPUI::ListState.new(count: 2_305, overdraw: 32).measure_all
    state.observe_items(1_964...2_160)
    reads = {}
    measurements = drive(probe: -> { (1_964...2_160).map { |i| state.bounds_for_item(i) } }) do |ui|
      ui.list(state:, height: 120) do |item, i|
        reads[i] = true
        item.row(style: GPUI.style(height: i.even? ? 24 : 36)) { |line| line.text(i.to_s) }
      end
    end
    assert_equal 2_305, reads.size
    assert_equal 196, measurements.compact.size
    assert_in_delta 24, measurements.first.height
    assert_in_delta 36, measurements.last.height
    assert_in_delta(97 * 60 + 24, measurements.last.y - measurements.first.y)
  end

  def test_geometry_queries_across_a_programmatic_jump_obey_gpui_nil_and_visibility
    state = GPUI::ListState.new(count: 2_100).measure_all
    state.observe_items(0...160, 1_000, 1_100...1_260)
    probe = lambda do
      [(0...160).all? { |index| state.item_is_above_viewport(index) },
       (1_100...1_260).all? { |index| state.item_is_below_viewport(index) },
       state.bounds_for_item(0), state.bounds_for_item(1_000)]
    end
    above, below, before, current = drive(keys: %w[tab enter tab], probe:) do |ui|
      ui.list(state:, height: 96) { |row, i| row.text("Row #{i}") }
      ui.button("Jump") { state.scroll_to(1_000) }
    end
    assert above
    assert below
    assert_nil before
    assert_operator current.height, :>, 0
  end

  def test_named_handle_moves_to_another_row_without_losing_native_focus
    state = GPUI::ListState.new(count: 2_300).with_uniform_item_height(28)
    handle = state.focus_handle
    state.splice_focusable(0...2_300, [handle] + Array.new(2_299, false))
    after_move = []
    probe = -> { [handle.index, handle.focused?, state.logical_scroll_top.item_ix] }
    result = drive(keys: %w[tab enter down], probe:) do |ui|
      ui.list(state:, height: 96) do |row, i|
        after_move << i if handle.index == 1
        row.text("Row #{i}")
      end
      ui.button("Move") do
        handle.focus
        state.splice_focusable(0...2, [false, handle])
        state.scroll_to(2_000)
      end
    end
    assert_equal [1, true, 2_000], result
    assert_includes after_move, 1, "GPUI should keep the focused offscreen row mounted"
    assert_includes after_move, 2_000
    assert_nil handle.focused?
  end

  def test_focus_state_and_default_laziness_do_not_require_materializing_the_model
    state = GPUI::ListState.new(count: 100_000)
    first = state.focus_handle
    state.splice_focusable(0...1, [first])
    first.focus
    indices = []
    result = drive(keys: %w[down], probe: -> { first.focused? }) do |ui|
      ui.list(state:, height: 120) do |row, i|
        indices << i
        row.text(i.to_s)
      end
    end
    assert result
    refute_empty indices
    assert_operator indices.uniq.size, :<, 100
  end

  def test_large_measurement_errors_are_not_replaced_by_generic_cache_limits
    state = GPUI::ListState.new(count: 2_260).measure_all
    reason = RuntimeError.new("late row failed")
    actual = assert_raises(RuntimeError) do
      drive do |ui|
        ui.list(state:, height: 128) do |row, i|
          raise reason if i == 2_230

          row.text("Row #{i}")
        end
      end
    end
    assert_same reason, actual
  end

  def test_remeasurement_keeps_only_painted_button_actions_and_their_focus
    state = GPUI::ListState.new(count: 2_120, overdraw: 0).measure_all
    actions = []
    drive(keys: %w[tab enter enter]) do |ui|
      ui.list(state:, height: 96) do |row, i|
        if i.zero?
          row.button("Recalculate") { actions << i; state.remeasure }
        else
          row.text("Entry #{i}")
        end
      end
    end
    assert_equal [0, 0], actions
  end

  def test_large_pixel_offset_does_not_retire_a_visible_row_as_temporary
    state = GPUI::ListState.new(count: 300, overdraw: 0).measure_all.scroll_to(0, offset: 60 * 24)
    actions = []
    drive(keys: %w[tab enter]) do |ui|
      ui.list(state:, height: 96) do |row, i|
        row.row(style: GPUI.style(height: 24)) do |line|
          if i == 60
            line.button("Open") { actions << i }
          else
            line.text(i.to_s)
          end
        end
      end
    end
    assert_equal [60], actions
  end

  def test_native_validation_rejects_stale_unbound_and_duplicate_focus_tokens
    state = GPUI::ListState.new(count: 2)
    session = GPUI::Session.new { |ui| ui.list(state:) { |row, i| row.text(i.to_s) } }
    frame = JSON.parse(session.snapshot)
    node = frame.fetch("children").first
    wire = node.fetch("variable")
    GPUI.send(:native_validate, JSON.generate(frame))
    [
      { "initial_focus" => [[0, 0]] },
      { "initial_focus" => [[2, 1]] },
      { "initial_focus" => [[0, 1], [1, 1]] },
      { "commands" => [{ kind: "focus", index: 0, token: 1 }] },
      { "commands" => [{ kind: "splice_focusable", first: 0, limit: 2, focusable: [1, 1], count: 2 }] }
    ].each do |invalid|
      node["variable"] = wire.merge(invalid)
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  ensure
    session&.close
  end
end
