# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class LazyListTest < Minitest::Test
  def teardown
    @app&.close
    @session&.close
  end

  def test_uniform_list_reads_only_requested_items_and_routes_buttons
    seen = []
    picked = GPUI.state(-1)
    @app = GPUI::Testing::Driver.new do |ui|
      ui.text("Selected: #{picked.value}")
      ui.uniform_list(count: 1_000_000, height: 320, row_height: 40, scroll_to: 999_999) do |item, i|
        seen << i
        item.row do |row|
          row.text("Record #{i}")
          row.button("Pick #{i}") { picked.value = i }
        end
      end
    end
    assert_empty seen
    wire = JSON.parse(@app.snapshot).fetch("children").last
    assert_equal ["list", 1_000_000, 320, 40, 999_999], wire.values_at("kind", "count", "height", "row_height", "scroll_to")
    assert @app.list_item(999_999).text?("Record 999999")
    assert @app.press("Pick 999999").text?("Selected: 999999")
    assert_equal [999_999], seen
    assert_raises(IndexError) { @app.list_item(-1) }
    assert_raises(IndexError) { @app.list_item(1_000_000) }
    assert_raises(IndexError) { @app.list_item(0, list: -1) }
    refute @app.closed?
  end

  def test_variable_height_and_scroll_events_are_scoped_to_current_generation
    events = []
    @session = GPUI::Session.new do |ui|
      ui.list(count: 40, height: 360, width: 300, alignment: :bottom,
              on_scroll: ->(first, limit) { events << [first, limit] }) do |row, i|
        row.column(style: GPUI.style(height: 30 + i % 5 * 10)) { |cell| cell.text("Item #{i}") }
      end
    end
    wire = JSON.parse(@session.snapshot).fetch("children").first
    assert_equal ["bottom", 300, nil, true], wire.values_at("alignment", "width", "row_height", "on_scroll")
    gen = wire.fetch("generation")
    items = JSON.parse(@session.list_items(0, gen, 38, 40))
    assert_equal [60, 70], items.map { |item| item.dig("style", "height") }
    assert_raises(IndexError) { @session.list_scroll(0, gen, 10, 41) }
    @session.list_scroll(0, gen, 32, 40)
    @session.list_scroll(0, gen, 1, 8)
    assert_equal [[32, 40]], events
    assert_equal [], JSON.parse(@session.list_items(0, gen, 3, 4))
  end

  def test_repeated_measurement_and_eviction_keep_only_live_handlers
    calls = []
    clicks = []
    @session = GPUI::Session.new do |ui|
      ui.button("outside") { clicks << :outside }
      ui.uniform_list(count: 10_000) do |row, index|
        calls << index
        row.button("Item #{index}") { clicks << index }
      end
    end
    gen = JSON.parse(@session.snapshot).dig("children", 1, "generation")
    first = JSON.parse(@session.list_items(0, gen, 0, 1)).first.fetch("id")
    rows = JSON.parse(@session.list_items(0, gen, 0, 3, false))
    assert_equal first, rows.first.fetch("id")
    assert_equal [0, 1, 2], calls
    redraw = JSON.parse(@session.list_items(0, gen, 0, 1))
    assert_equal first, redraw.first.fetch("id")
    @session.list_items(0, gen, 201, 202)
    @session.snapshot(first)
    assert_empty clicks
    @session.snapshot(0)
    assert_equal [:outside], clicks
  end

  def test_state_subscriptions_retire_with_rows_and_driver_close
    models = [GPUI.state("A"), GPUI.state("B")]
    @session = GPUI::Session.new do |ui|
      ui.list(count: 2) { |row, index| row.text(models.fetch(index).value) }
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    @session.start
    @session.list_items(0, gen, 0, 1)
    @session.list_items(0, gen, 1, 2)
    models.first.value = "not visible"
    refute @session.busy?
    models.last.value = "changed"
    assert @session.busy?
    @session.close
    models.last.value = "detached"
    refute @session.busy?
  end

  def test_argument_bounds_and_empty_models
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.list(count: 1, scroll_revision: -1) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.uniform_list(count: 1, scroll_revision: 2**64) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.list(count: 1) } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.list(count: -1) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.list(count: 2, alignment: :left) {} } }
    assert_raises(IndexError) { GPUI.build { |ui| ui.list(count: 2, scroll_to: 2) {} } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.list(count: 1, on_scroll: 1) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.uniform_list(count: 1, row_height: 0) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.uniform_list(count: 1, height: 0) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.uniform_list(count: 1, width: -1) {} } }
    @app = GPUI::Testing::Driver.new do |ui|
      ui.list(count: 0) { raise "empty list must not read" }
      ui.list(count: 1) { |row, _| row.text("second") }
    end
    assert_raises(IndexError) { @app.list_item(0) }
    assert @app.list_item(0, list: 1).text?("second")
    @app.close
    assert_raises(IOError) { @app.list_item(0) }
  end

  def test_revision_disambiguates_repeated_explicit_scroll_requests
    revision = GPUI.state(0)
    @session = GPUI::Session.new do |ui|
      ui.list(count: 10, scroll_to: 9, scroll_revision: revision.value) { |row, i| row.text(i.to_s) }
      ui.uniform_list(count: 10, scroll_to: 0, scroll_revision: revision.value) { |row, i| row.text(i.to_s) }
    end
    extract = -> { JSON.parse(@session.snapshot).fetch("children").map { |n| n.values_at("scroll_to", "scroll_revision") } }
    assert_equal [[9, 0], [0, 0]], extract.call
    assert_equal [[9, 0], [0, 0]], extract.call
    revision.value += 1
    assert_equal [[9, 1], [0, 1]], extract.call
  end

  def test_stable_focus_across_frames_does_not_reactivate_stale_button_tokens
    picked = []
    @session = GPUI::Session.new do |ui|
      2.times do |list|
        ui.uniform_list(count: 2) do |row, index|
          row.row { |line| 2.times { |slot| line.button("Pick") { picked << [list, index, slot] } } }
        end
      end
    end
    capture = lambda do
      gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
      2.times.flat_map do |list|
        JSON.parse(@session.list_items(list, gen, 0, 2)).flat_map { |row| row.fetch("children") }
      end
    end
    before = capture.call
    after = capture.call
    focus = before.map { |button| button.fetch("focus_key") }
    assert_equal 8, focus.uniq.size
    assert_equal focus, after.map { |button| button.fetch("focus_key") }
    assert_empty before.map { |button| button.fetch("id") } & after.map { |button| button.fetch("id") }
    @session.snapshot(before.first.fetch("id"))
    assert_empty picked
  end

  def test_same_draw_remeasurement_retires_a_replaced_action
    hits = []
    title = "More"
    @session = GPUI::Session.new do |ui|
      ui.list(count: 1) { |row, _| row.button(title) { hits << title } }
      ui.container_query { |box| box.button(title) { hits << title } }
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    measure = lambda do
      [JSON.parse(@session.list_items(0, gen, 0, 1)).first,
       JSON.parse(@session.container_content(1, gen, 100, 50))]
    end
    first = measure.call
    title = "Delete"
    replacement = measure.call
    first.zip(replacement) do |old, current|
      refute_equal old.fetch("id"), current.fetch("id")
      refute_equal old.fetch("focus_key"), current.fetch("focus_key")
    end
    @session.update(first[0].fetch("id"))
    assert_empty hits
  end

  def test_same_draw_rebinding_a_key_to_another_action_drops_the_old_token
    hits = []
    destructive = false
    @session = GPUI::Session.new do |ui|
      ui.list(count: 1) do |row, _|
        if destructive
          row.button("Confirm", focus_key: :selection) { hits << :delete }
        else
          row.button("Confirm", focus_key: :selection) { hits << :open }
        end
      end
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    old = JSON.parse(@session.list_items(0, gen, 0, 1)).first
    destructive = true
    current = JSON.parse(@session.list_items(0, gen, 0, 1)).first
    refute_equal old.fetch("focus_key"), current.fetch("focus_key")
    @session.update(old.fetch("id"))
    assert_empty hits
  end

  def test_item_keys_are_lazy_and_never_serialized_or_reused_after_eviction
    reads = []
    key = ->(i) { reads << i; "private-line-#{i}" }
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 1_000_000, item_key: key, focus_key: "private-list") do |row, _|
        row.button("Open", focus_key: "private-action") {}
      end
    end
    root = @session.snapshot
    refute_includes root, "private-"
    assert_empty reads
    gen = JSON.parse(root).dig("children", 0, "generation")
    measure = ->(i) { JSON.parse(@session.list_items(0, gen, i, i + 1)).fetch(0) }
    first = measure.call(31)
    refute_includes first.to_s, "private-"
    refute_includes first.to_s, __FILE__
    measure.call(99)
    last = measure.call(31)
    assert_equal [31, 99, 31], reads
    refute_equal first.fetch("focus_key"), last.fetch("focus_key")
    refute_equal first.fetch("id"), last.fetch("id")
  end

  def test_invalid_identity_keys_are_rejected
    GPUI.build do |ui|
      assert_raises(TypeError) { ui.list(count: 1, item_key: false) {} }
      assert_raises(TypeError) { ui.uniform_list(count: 1, focus_key: []) {} }
      assert_raises(ArgumentError) { ui.container_query(focus_key: " ") {} }
      assert_raises(TypeError) { ui.button("Open", focus_key: false) {} }
    end
    @session = GPUI::Session.new do |ui|
      ui.list(count: 2, item_key: ->(_) { :same }) { |row, _| row.button("Open") {} }
      ui.list(count: 1, item_key: ->(_) { nil }) { |row, _| row.text("Nil") }
      ui.uniform_list(count: 1) do |row, _|
        row.row { |line| 2.times { line.button("Pick", focus_key: :same) {} } }
      end
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    @session.list_items(0, gen, 0, 1)
    assert_raises(ArgumentError) { @session.list_items(0, gen, 1, 2, false) }
    assert_raises(ArgumentError) { @session.list_items(1, gen, 0, 1) }
    assert_raises(ArgumentError) { @session.list_items(2, gen, 0, 1) }
  end

  def test_duplicate_explicit_list_owners_are_rejected
    @session = GPUI::Session.new do |ui|
      2.times { ui.list(count: 1, focus_key: :mail) { |row, _| row.button("Pick") {} } }
    end
    assert_raises(ArgumentError) { @session.snapshot }
  end

  def test_malformed_requests_and_unsupported_row_controls
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 1_500) { |row, _| row.scroll_anchor(GPUI::ScrollHandle.new.anchor) { |box| box.text("Orphan") } }
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    assert_raises(IndexError) { @session.list_items(-1, gen, 0, 1) }
    assert_raises(IndexError) { @session.list_items(0, gen, -1, 0) }
    assert_raises(IndexError) { @session.list_items(0, gen, 3, 2) }
    assert_raises(IndexError) { @session.list_items(0, gen, 0, 1_025) }
    error = assert_raises(ArgumentError) { @session.list_items(0, gen, 0, 1) }
    assert_match(/anchor must belong/, error.message)
  end

  def test_lazy_cells_require_one_non_streaming_element
    @session = GPUI::Session.new do |ui|
      ui.list(count: 3) do |row, index|
        case index
        when 1
          row.text("One")
          row.text("Two")
        when 2
          row.scroll(height: 80) do |box|
            box.scroll_anchor(GPUI::ScrollHandle.new.anchor) { |cell| cell.text("Untracked") }
          end
        end
      end
    end
    gen = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    2.times do |index|
      error = assert_raises(ArgumentError) { @session.list_items(0, gen, index, index + 1) }
      assert_match(/one element/, error.message)
    end
    error = assert_raises(ArgumentError) { @session.list_items(0, gen, 2, 3) }
    assert_match(/anchor must belong/, error.message)
  end
end
