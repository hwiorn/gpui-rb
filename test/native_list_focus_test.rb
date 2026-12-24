# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeListFocusTest < Minitest::Test
  def teardown
    @session&.close
  end

  def render(state, &item)
    @session = GPUI::Session.new do |ui|
      ui.list(state:, height: 120, &item)
    end
    wire
  end

  def wire
    JSON.parse(@session.snapshot).fetch("children").first
  end

  # allium:GPUI/ScopeRows
  def test_measure_all_accepts_the_entire_model_without_prebuilding_it
    state = GPUI::ListState.new(count: 100_000).measure_all
    state.reset_with_uniform_height(2_500, 28).splice(2_500...2_500, 10)
    calls = []
    first = render(state) { |item, i| calls << i; item.text(i.to_s) }
    assert_empty calls
    assert_equal 2_510, state.item_count
    assert_equal %w[measure_all reset_with_uniform_height splice], first.dig("variable", "commands").map { |c| c["kind"] }
    assert_operator JSON.generate(first).bytesize, :<, 1_000
    gen = first.fetch("generation")
    3.times do |page|
      start = page * 800
      batch = JSON.parse(@session.list_items(0, gen, start, start + 800, page.zero?))
      assert_equal 800, batch.size
    end
    assert_equal (0...2_400).to_a, calls
    assert_raises(ArgumentError) { state.splice(0...0, 100_000) }
    assert_equal 2_510, state.item_count
  end

  def test_all_three_geometry_queries_keep_more_than_128_requested_indices
    state = GPUI::ListState.new(count: 4_000)
    180.times do |i|
      assert_nil state.bounds_for_item(i)
      state.item_is_above_viewport(i + 180)
      state.item_is_below_viewport(i + 360)
    end
    frame = render(state) { |item, i| item.text(i.to_s) }
    assert_equal (0...540).to_a, frame.dig("variable", "observe").sort
    state.unobserve_items(0...500, 539).observe_items(10..12, 10)
    assert_equal [10, 11, 12, *(500..538)], wire.dig("variable", "observe").sort
    assert_raises(IndexError) { state.observe_items(0, 3_999..4_000) }
    refute_includes state.observed_items, 0
    state.reset(12)
    assert_equal [10, 11], state.observed_items.sort
    state.clear_observations
    assert_empty wire.dig("variable", "observe")
  end

  def test_focus_handles_survive_replacement_and_reject_duplicate_or_foreign_ownership
    state = GPUI::ListState.new(count: 4)
    first = state.focus_handle
    last = state.focus_handle
    assert_instance_of GPUI::ListFocusHandle, first
    assert_nil first.index
    assert_nil first.focused?
    assert_raises(IndexError) { first.focus }
    state.splice_focusable(0...4, [first, false, true, last])
    assert_equal 0, first.index
    assert_equal 3, last.index
    assert_raises(ArgumentError) { state.splice_focusable(1...2, [first]) }
    assert_raises(ArgumentError) { state.splice_focusable(0...1, [first, first]) }
    other = GPUI::ListState.new(count: 2)
    assert_raises(ArgumentError) { other.splice_focusable(0...1, [last]) }
    state.splice_focusable(0...4, [last, false, first])
    assert_equal 2, first.index
    assert_equal 0, last.index
    state.splice(0...0, 2)
    assert_equal 4, first.index
    assert_same first, first.focus
    result = render(state) { |item, i| item.text(i.to_s) }
    assert_equal "focus", result.dig("variable", "commands", -1, "kind")
    state.reset(1)
    assert_nil first.index
    assert_nil last.index
    state.splice_focusable(0...1, [last])
    assert_equal 0, last.index
  end

  def test_large_focusable_splices_do_not_require_large_geometry_subscriptions
    state = GPUI::ListState.new(count: 0)
    rows = Array.new(2_400, false)
    rows[-1] = handle = state.focus_handle
    state.splice_focusable(0...0, rows)
    rows.clear
    wire = render(state) { |row, i| row.text(i.to_s) }
    assert_equal 2_399, handle.index
    assert_equal 2_400, wire.dig("variable", "commands", 0, "focusable").size
    assert_empty wire.dig("variable", "observe")
  end

  def test_default_unmeasured_model_stays_lazy_and_does_not_send_model_sized_arrays
    calls = []
    state = GPUI::ListState.new(count: 100_000)
    frame = render(state) { |row, i| calls << i; row.text(i.to_s) }
    assert_equal false, frame.dig("variable", "measure_all")
    assert_operator @session.snapshot.bytesize, :<, 1_500
    @session.list_items(0, wire.fetch("generation"), 98_000, 98_002)
    assert_equal [98_000, 98_001], calls
  end

  def test_intermediate_measurement_rows_release_callbacks_while_retaining_focus_history
    state = GPUI::ListState.new(count: 2_500).measure_all
    clicked = []
    frame = render(state) { |item, i| item.button("Action #{i}") { clicked << i } }
    gen = frame.fetch("generation")
    first = JSON.parse(@session.list_items(0, gen, 0, 1)).first
    @session.list_items(0, gen, 50, 90, false)
    @session.list_measurement_checkpoint(0, gen)
    view = @session.instance_variable_get(:@lists).first
    assert_empty view.items
    assert_empty view.buttons
    assert_nil @session.list_measurement_checkpoint(0, gen - 1)
    @session.list_items(0, gen, 0, 1, false)
    @session.snapshot(first.fetch("id"))
    assert_empty clicked
  end

  def test_activity_example_rebinds_first_row_after_reset
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/native_list.rb", __dir__))
    app.press("Measure all")
    app.press("Focus first")
    app.press("Append five")
    assert app.text?("45 entries")
    app.press("Reset")
    app.press("Focus first")
    app.list_item(0)
    assert app.text?("Entry 1")
  ensure
    app&.close
  end

  def test_custom_item_keys_stay_unique_across_measurement_checkpoints
    state = GPUI::ListState.new(count: 2_500).measure_all
    @session = GPUI::Session.new do |ui|
      ui.list(state:, item_key: ->(i) { i == 1_000 ? 0 : i }) { |row, i| row.text(i.to_s) }
    end
    gen = wire.fetch("generation")
    @session.list_items(0, gen, 0, 1)
    @session.list_measurement_checkpoint(0, gen)
    assert_equal 1, JSON.parse(@session.list_items(0, gen, 0, 1, false)).size
    @session.list_measurement_checkpoint(0, gen)
    assert_raises(ArgumentError) { @session.list_items(0, gen, 1_000, 1_001, false) }
  end

  def test_named_handles_survive_acknowledgement_new_generation_and_remount
    state = GPUI::ListState.new(count: 3)
    first = state.focus_handle
    state.splice_focusable(0...2, [first, true])
    initial = render(state) { |row, i| row.text(i.to_s) }
    token = initial.dig("variable", "commands", 0, "focusable", 0)
    report = JSON.generate(ack: 1, count: 3, top: [0, 0], viewport: [12, 12, 300, 100],
                           at_end: nil, following: false, dragging: false, offset: [0, 0], max: [0, 0],
                           focused: token, items: [])
    @session.list_report(0, initial["generation"], report)
    assert first.focused?
    current = wire
    assert_equal [[0, token], [1, true]], current.dig("variable", "initial_focus")
    assert_empty current.dig("variable", "commands")
    @session.close
    assert_nil first.focused?
    first.focus
    restored = render(state) { |row, i| row.text(i.to_s) }
    assert_equal [[0, token], [1, true]], restored.dig("variable", "initial_focus")
    assert_equal ["focus", 0, token], restored.dig("variable", "commands", 0).values_at("kind", "index", "token")
  end
end
