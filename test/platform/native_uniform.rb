# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

raise "uniform tests require the in-memory platform" unless defined?(GPUI::TEST_PLATFORM) && GPUI::TEST_PLATFORM

class NativeUniformPlatformTest < Minitest::Test
  def observe(scroll, count: 100, **options)
    raise "an app is already active" if GPUI.instance_variable_get(:@windows)

    app = GPUI::Windows.new
    GPUI.instance_variable_set(:@windows, app)
    begin
      @reads = []
      @drawn = []
      mark = GPUI::UniformListDecoration.new do |drawing, snapshot|
        @drawn << snapshot
        drawing.rect(0, snapshot.row_y(snapshot.first), 3, snapshot.row_height, fill: "#265fa8")
      end
      app.window(size: [360, 240]) do |ui|
        ui.uniform_list(count:, track_scroll: scroll, width: 180, height: 80, row_height: 20,
                        decoration: mark, **options) do |row, i|
          @reads << i
          row.text("Row #{i}", style: GPUI.style(width: i == 57 ? 540 : 128))
        end
        ui.button("Refresh") { scroll.snapshot }
      end
      GPUI.send(:test_keys, app.frames, %w[tab enter tab])
      refute_nil scroll.snapshot
      assert_includes @drawn, scroll.snapshot
      scroll.snapshot
    ensure
      app.shutdown
      GPUI.instance_variable_set(:@windows, nil)
      GPUI.instance_variable_set(:@callback_error, nil)
    end
  end

  def test_removing_the_flip_resets_an_uncontrolled_list
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab enter tab]) }
    flipped = GPUI.state(true)
    reads = { true => [], false => [] }
    GPUI.run do |ui|
      flip = flipped.value
      ui.button("Swap") { flipped.value = false }
      ui.uniform_list(count: 100, height: 80, row_height: 20, y_flipped: flip,
                      focus_key: :orders, scroll_to: 25, scroll_revision: flip ? 0 : 1) do |row, i|
        reads.fetch(flip) << i
        row.text(i.to_s)
      end
    end
    assert_includes reads.fetch(true), 25
    assert_includes reads.fetch(false), 25
    assert_includes reads.fetch(true), 22
    assert_includes reads.fetch(false), 28
    refute_includes reads.fetch(false), 22
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_native_strategies_and_offsets
    [[1, :top, false, 0, 0], [1, :top, true, 0, 1], [10, :top, false, 1, 9],
     [10, :center, true, 1, 8], [99, :nearest, false, 0, 96]].each do |index, strategy, strict, offset, expected|
      scroll = GPUI::UniformListScrollHandle.new
      scroll.scroll_to_item(index, strategy:, strict:, offset:)
      view = observe(scroll)
      assert_equal expected, view.logical_scroll_top_index
      assert view.scrollable
      assert_includes @reads, index
      assert_nil scroll.snapshot
    end
  end

  def test_native_bottom_is_safe_when_flipped
    [true, false].each do |flip|
      scroll = GPUI::UniformListScrollHandle.new
      scroll.scroll_to_bottom
      measured = observe(scroll, y_flipped: flip)
      assert_equal flip, measured.y_flipped
      assert_equal (flip ? 3 : 96), measured.logical_scroll_top_index
      assert measured.scrolled_to_end
      assert_in_delta 0, measured.row_y(measured.logical_scroll_top_index), 0.1
    end
  end

  def test_native_sampled_width_and_inferred_height
    scroll = GPUI::UniformListScrollHandle.new
    measured = observe(scroll, width_from_item: 57, horizontal_sizing: :unconstrained)
    assert_includes @reads, 57
    assert_operator measured.content_width, :>, measured.width
    assert_operator @reads.uniq.size, :<, 10
    short = observe(GPUI::UniformListScrollHandle.new, count: 2, sizing: :infer)
    assert_in_delta 40, short.height, 0.1
    refute short.scrollable
    assert_nil short.scrolled_to_end
  end

  def test_native_uniform_options_are_validated_at_the_wire_boundary
    scroll = GPUI::UniformListScrollHandle.new
    scroll.scroll_to_item(2, offset: 1, strategy: :top)
    session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 4, track_scroll: scroll) { |row, _| row.text("Row") }
    end
    json = session.snapshot
    GPUI.send(:native_validate, json)
    [
      ->(w) { w["y_flipped"] = 1 },
      ->(w) { w["sizing"] = "bad" },
      ->(w) { w["horizontal_sizing"] = "bad" },
      ->(w) { w["width_from_item"] = 4 },
      ->(w) { w["command"]["index"] = 4 },
      ->(w) { w["command"]["offset"] = 512 },
      ->(w) { w["command"]["revision"] = 0 },
      ->(w) { w["command"]["strategy"] = "bad" },
      ->(w) { w.delete("owner") }
    ].each do |change|
      frame = JSON.parse(json)
      change.call(frame.dig("children", 0, "uniform"))
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
    end
  ensure
    session&.close
  end
end
