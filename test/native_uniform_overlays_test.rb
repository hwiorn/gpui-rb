# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

# allium:GPUI/ScopeUniform
class NativeUniformOverlaysTest < Minitest::Test
  def teardown
    @session&.close
  end

  def test_intrinsic_height_samples_one_row_and_accepts_fractional_native_metrics
    reads = []
    mount(row_height: :auto, height: :auto, width_from_item: 83) do |row, index|
      reads << index
      row.text("Item #{index}")
    end
    assert_equal "auto", @wire.fetch("row_height")
    assert_equal "infer", @wire.dig("uniform", "sizing")
    assert_equal 83, @wire.dig("uniform", "width_from_item")
    assert_empty reads
    rows(83, 84)
    rows(83, 84, fresh: false)
    assert_equal [83], reads
    publish(geometry(row_height: 20.5))
    assert_equal 20.5, @scroll.snapshot.row_height
    [0, -1, "20"].each do |bad|
      assert_raises(ArgumentError) { publish(geometry(row_height: bad)) }
    end
  end

  def test_pending_target_precedes_measured_flipped_fractional_top_until_acknowledged
    mount(y_flipped: true)
    publish(geometry(y_flipped: true))
    assert_equal 94, @scroll.logical_scroll_top_index
    assert_equal(-0.25, @scroll.snapshot.row_y(94))
    @scroll.scroll_to_item(75, strategy: :center)
    assert_equal 75, @scroll.logical_scroll_top_index
    @wire = JSON.parse(@session.snapshot).fetch("children").first
    publish(geometry(y_flipped: true), 0)
    assert_equal 75, @scroll.logical_scroll_top_index
    publish(geometry(y_flipped: true, top: 77), 1)
    assert_equal 77, @scroll.logical_scroll_top_index
    assert_equal(-0.25, @scroll.snapshot.row_y(77))
  end

  def test_same_geometry_acknowledgement_releases_pending_index_and_notifies_readers
    @scroll = GPUI::UniformListScrollHandle.new
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 100, height: 80, row_height: 20, track_scroll: @scroll) { |row, i| row.text(i.to_s) }
      ui.text("Top #{@scroll.logical_scroll_top_index}")
    end
    @wire = JSON.parse(@session.snapshot).fetch("children").first
    @session.start
    publish(geometry)
    @scroll.scroll_to_item(6)
    @wire = JSON.parse(@session.snapshot).fetch("children").first
    assert_equal 6, @scroll.logical_scroll_top_index
    publish(geometry, 1)
    assert_equal 5, @scroll.logical_scroll_top_index
    assert @session.busy?
  end

  def test_mounted_empty_list_has_logical_zero_but_no_fabricated_observation
    mount(count: 0)
    assert_nil @scroll.snapshot
    assert_equal 0, @scroll.logical_scroll_top_index
    @session.close
    assert_nil @scroll.logical_scroll_top_index
  end

  def test_bottom_requests_report_a_real_data_target_not_the_native_sentinel
    [false, true].each do |flip|
      mount(y_flipped: flip)
      @scroll.scroll_to_bottom
      assert_equal(flip ? 0 : 99, @scroll.logical_scroll_top_index)
      assert_nil @scroll.snapshot
      @wire = JSON.parse(@session.snapshot).fetch("children").first
      publish(geometry(y_flipped: flip, top: flip ? 4 : 95), 1)
      assert_equal(flip ? 4 : 95, @scroll.logical_scroll_top_index)
      @session.close
    end
  end

  def test_ordered_decorations_use_real_lazy_buttons_and_retire_stale_actions
    clicks = []
    mark = GPUI::UniformListDecoration.new do |draw, view|
      draw.rect(0, view.row_y(view.first), 4, 8, fill: "#265fa8")
    end
    badge = GPUI::UniformListDecoration.interactive do |ui, view|
      ui.button("Pin #{view.first}") { clicks << view.first }
    end
    decorations = [mark, badge]
    mount(decoration: decorations)
    decorations.clear
    rows(5, 10)
    canvas, controls = decorate(geometry)
    decorations.replace([mark, badge])
    assert_equal "canvas", canvas.fetch("kind")
    assert_equal(-0.25, canvas.dig("shapes", 0, "y"))
    refute canvas.key?("live")
    button = controls.fetch("live").fetch("children").first
    assert_equal "button", button.fetch("kind")
    rows(20, 25)
    current = decorate(geometry(top: 20)).last.fetch("live").fetch("children").first
    refute_equal button.fetch("id"), current.fetch("id")
    @session.update(button.fetch("id"))
    assert_empty clicks
    @wire = JSON.parse(@session.snapshot).fetch("children").first
    rows(20, 25)
    current = decorate(geometry(top: 20)).last.fetch("live").fetch("children").first
    @session.update(current.fetch("id"))
    assert_equal [20], clicks
  end

  def test_failed_later_layer_cannot_publish_callbacks_for_an_undelivered_frame
    [:raise, :oversized].each do |error|
      clicks = []
      revision = 0
      badge = GPUI::UniformListDecoration.interactive do |ui, _|
        current = revision
        ui.button("Open") { clicks << current }
      end
      tail = GPUI::UniformListDecoration.interactive do |ui, _|
        raise "overlay failed" if revision == 1 && error == :raise

        ui.text(revision == 1 ? "x" * 1_048_576 : "Ready")
      end

      mount(decoration: [badge, tail])
      rows(5, 10)
      previous = decorate(geometry).first.fetch("live").fetch("children").first.fetch("id")
      revision = 1
      rows(5, 10)
      exception = assert_raises(error == :raise ? RuntimeError : ArgumentError) { decorate(geometry) }
      assert_equal(error == :raise ? "overlay failed" : "uniform overlay exceeds 1 MiB", exception.message)
      @session.update(previous)
      assert_empty clicks, "a callback from a failed overlay escaped"

      @wire = JSON.parse(@session.snapshot).fetch("children").first
      revision = 2
      rows(5, 10)
      valid = decorate(geometry).first.fetch("live").fetch("children").first.fetch("id")
      @session.update(valid)
      assert_equal [2], clicks
      @session.close
    end
  end

  def test_live_overlay_does_not_allow_render_time_writes_or_recursive_lazy_content
    value = GPUI.state(0)
    overlay = GPUI::UniformListDecoration.interactive do |ui, view|
      if view.first == 5
        value.value += 1
      else
        ui.uniform_list(count: 2) { |row, i| row.text("Nested #{i}") }
      end
    end
    mount(decoration: overlay)
    assert_raises(RuntimeError) { decorate(geometry) }
    assert_equal 0, value.value
    assert_raises(ArgumentError) { decorate(geometry(top: 7)) }
    assert_nil @scroll.snapshot
  end

  def test_invalid_layer_sets_and_dimensions_fail_before_prepaint
    mark = GPUI::UniformListDecoration.new { |_, _| }
    [[], [mark, :invalid], [[mark]]].each do |decoration|
      assert_raises(ArgumentError, TypeError) do
        GPUI.build { |ui| ui.uniform_list(count: 3, decoration:) { |row, i| row.text(i.to_s) } }
      end
    end
    assert_raises(ArgumentError) { GPUI::UniformListDecoration.interactive }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.uniform_list(count: 1, row_height: :unknown) {} } }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.uniform_list(count: 1, height: :unknown) {} } }
  end

  private

  def mount(**options, &item)
    @scroll = GPUI::UniformListScrollHandle.new
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 100, height: 80, row_height: 20, track_scroll: @scroll, **options,
                      &(item || ->(row, i) { row.text("Row #{i}") }))
    end
    @wire = JSON.parse(@session.snapshot).fetch("children").first
    @session.start
  end

  def rows(first, limit, fresh: true)
    @session.list_items(@wire.fetch("id"), @wire.fetch("generation"), first, limit, fresh)
  end

  def target
    [@wire.fetch("id"), @wire.fetch("generation"), @wire.dig("uniform", "owner")]
  end

  def decorate(metrics)
    JSON.parse(@session.uniform_decoration(*target, metrics))
  end

  def publish(metrics, revision = 0)
    @session.uniform_snapshot(*target, revision, metrics)
  end

  def geometry(y_flipped: false, top: y_flipped ? 94 : 5, row_height: 20.0)
    physical = y_flipped ? 99 - top : top
    size = row_height.is_a?(Numeric) ? row_height : 20
    visible = size.positive? ? (80.25 / size).ceil : 5
    JSON.generate(first: y_flipped ? top - visible + 1 : top, limit: y_flipped ? top + 1 : top + visible,
                  row_height:, count: 100, width: 222.0, height: 80.0, offset_x: 0.0,
                  offset_y: -(physical * size + 0.25), content_width: 222.0, content_height: 100.0 * size,
                  y_flipped:, scrollable: true, scrolled_to_end: false)
  end
end
