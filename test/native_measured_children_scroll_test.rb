# frozen_string_literal: true
# allium:GPUI/ScopeComposition allium:GPUI/ScopeRows allium:GPUI/ScopeUniform
require "minitest/autorun"
require "gpui"

class NativeMeasuredChildrenScrollTest < Minitest::Test
  def setup
    @handle = GPUI::ScrollHandle.new
  end

  def teardown
    @app&.close
  end

  def frame
    JSON.parse(@app.snapshot).fetch("children").last
  end

  def query(node)
    JSON.parse(@app.container_content(node["id"], node["generation"], 140, 90))
  end

  def rows(node, range)
    JSON.parse(@app.list_items(node["id"], node["generation"], range.begin, range.end))
  end

  def report(wire)
    data = { offset: [0, 0], max_offset: [0, 0], bounds: [0, 0, 90, 60],
             logical_scroll_top: [0, 0], logical_scroll_bottom: [0, 0], items: [[0, 0, 90, 20]] }
    @app.scroll_snapshot(wire.fetch("owner"), wire.fetch("revision"), JSON.generate(data))
  end

  def test_all_axes_reuse_scroll_ids_and_route_button_clicks
    hits = []
    @app = GPUI::Session.new do |ui|
      ui.container_query do |panel|
        %i[vertical horizontal both].each do |axis|
          panel.scroll(axis:, height: 60, width: 90, restrict_scroll_to_axis: axis == :both) do |pane|
            pane.button("Open") { hits << axis }
          end
        end
      end
    end
    node = frame
    children = query(node)["children"]
    assert_equal [nil, "horizontal", "both"], children.map { |n| n["axis"] }
    assert children.last["restrict_scroll_to_axis"]
    assert_equal [90, 60], children.last["style"].values_at("width", "height")
    ids = children.map { |n| n["id"] }
    assert_equal 3, ids.uniq.length
    assert_equal ids, query(node)["children"].map { |n| n["id"] }
    @app.update(children.last.dig("children", 0, "id"))
    assert_equal [:both], hits
  end

  def test_scoped_anchor_report_and_eviction
    log = []
    anchor = @handle.anchor
    anchor.scroll_to
    @app = GPUI::Session.new do |ui|
      ui.uniform_list(count: 4) do |row, i|
        if i == 0
          row.scroll(height: 60, handle: @handle, on_scroll: ->(snapshot) { log << snapshot.children_count }) do |area|
            area.scroll_anchor(anchor) { |target| target.text("Target") }
          end
        else
          row.text("Next")
        end
      end
    end
    node = frame
    @app.start
    scroll = rows(node, 0...1).first
    wire = scroll["tracking"]
    assert_equal({ "op" => "anchor", "id" => 0 }, wire.fetch("command"))
    assert_equal wire["owner"], scroll.dig("children", 0, "owner")
    report(wire)
    assert_equal [1], log
    refute_nil @handle.snapshot
    node = frame
    again = rows(node, 0...1).first.fetch("tracking")
    assert_equal wire["owner"], again["owner"]
    refute again.key?("command")
    rows(node, 1...2)
    assert_nil @handle.snapshot
    assert_nil report(wire)
    assert_equal [1], log
  end

  def test_moving_one_handle_to_a_different_row_invalidates_old_reports
    hits = []
    @app = GPUI::Session.new do |ui|
      ui.list(count: 2) do |row, i|
        row.scroll(height: 40, handle: @handle, on_scroll: ->(_) { hits << i }) { |pane| pane.text("Item") }
      end
    end
    node = frame
    @app.start
    before = rows(node, 0...1).first.fetch("tracking")
    after = rows(node, 1...2).first.fetch("tracking")
    refute_equal before["owner"], after["owner"]
    assert_nil report(before)
    report(after)
    assert_equal [1], hits
  end

  def test_unacknowledged_command_is_not_replayed_after_eviction
    @app = GPUI::Session.new do |ui|
      ui.uniform_list(count: 2) do |row, i|
        if i.zero?
          row.scroll(height: 40, handle: @handle) { |body| body.text("Item") }
        else
          row.text("Other")
        end
      end
    end
    @handle.scroll_to_bottom
    node = frame
    @app.start
    assert_equal "bottom", rows(node, 0...1).first.dig("tracking", "command", "op")
    rows(node, 1...2)
    assert_nil rows(node, 0...1).first.dig("tracking", "command")
  end

  def test_duplicate_bindings_and_failed_batches_retire_provisional_owners
    @app = GPUI::Session.new do |ui|
      ui.list(count: 2) do |row|
        row.scroll(height: 40, handle: @handle) { |body| body.text("Row") }
      end
    end
    node = frame
    @app.start
    first = rows(node, 0...1).first.fetch("tracking")
    report(first)
    refute_nil @handle.snapshot
    assert_raises(ArgumentError) { rows(node, 0...2) }
    assert_nil @handle.snapshot
    assert_nil report(first)
    retry_owner = rows(node, 0...1).first.dig("tracking", "owner")
    refute_equal first["owner"], retry_owner
  end

  def test_nested_eviction_releases_descendant_and_bounds_registry
    @app = GPUI::Session.new do |ui|
      ui.list(count: 50) do |record, i|
        record.container_query do |panel|
          panel.scroll(height: 50, handle: @handle) { |area| area.text("Item #{i}") }
        end
      end
    end
    parent = frame
    @app.start
    previous = nil
    50.times do |i|
      nested = rows(parent, i...(i + 1)).first
      if previous
        assert_nil @handle.snapshot
        assert_nil report(previous)
      end
      previous = query(nested).fetch("tracking")
      report(previous)
      refute_nil @handle.snapshot
    end
    registry = @app.instance_variable_get(:@scrolls)
    assert_equal 1, registry.instance_variable_get(:@lazy).size
    @app.close
    assert_nil @handle.snapshot
  end

  def test_failed_second_view_keeps_first_view_live
    @app = GPUI::Session.new do |ui|
      2.times do |n|
        ui.container_query(focus_key: n) do |panel|
          panel.scroll(height: 80, handle: @handle) { |inner| inner.text("View #{n}") }
        end
      end
    end
    left, right = JSON.parse(@app.snapshot)["children"]
    @app.start
    owner = query(left).fetch("tracking")
    assert_raises(ArgumentError) { query(right) }
    report(owner)
    refute_nil @handle.snapshot
  end

  def test_duplicate_root_and_lazy_handle_do_not_steal_root_callbacks
    @app = GPUI::Session.new do |ui|
      ui.scroll(height: 40, handle: @handle) { |body| body.text("Main") }
      ui.container_query { |panel| panel.scroll(height: 80, handle: @handle) {} }
    end
    parent, node = JSON.parse(@app.snapshot)["children"]
    @app.start
    error = assert_raises(ArgumentError) { query(node) }
    assert_match(/duplicate scroll handle/, error.message)
    report(parent.fetch("tracking"))
    refute_nil @handle.snapshot
  end
end
