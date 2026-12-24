# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

class NativeUniformTest < Minitest::Test
  def teardown
    @session&.close
  end

  def mount(**options)
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 100, height: 80, row_height: 20, **options) { |row, index| row.text("Row #{index}") }
    end
    frame
  end

  def frame
    JSON.parse(@session.snapshot).fetch("children").first
  end

  # allium:GPUI/UniformRows
  def test_sizing_width_sample_and_inversion_preserve_lazy_rendering
    reads = []
    @session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 10_000_000, height: 96, width_from_item: 489, y_flipped: true,
                      sizing: :infer, horizontal_sizing: :unconstrained) do |row, i|
        reads << i
        row.text(i.to_s)
      end
    end
    wire = frame
    assert_equal({"sizing" => "infer", "horizontal_sizing" => "unconstrained",
                  "width_from_item" => 489, "y_flipped" => true}, wire.fetch("uniform"))
    assert_empty reads
    @session.list_items(wire.fetch("id"), wire.fetch("generation"), 489, 490)
    assert_equal [489], reads
  end

  def test_navigation_validates_and_reissues_only_on_new_command
    handle = GPUI::UniformListScrollHandle.new
    assert_nil handle.snapshot
    assert_nil handle.logical_scroll_top_index
    assert_nil handle.scrolled_to_end?
    assert_nil handle.scrollable?
    assert_nil handle.y_flipped?
    handle.scroll_to_item(7, strategy: :center, offset: 2, strict: true)
    first = mount(track_scroll: handle)
    @session.start
    request = first.dig("uniform", "command")
    assert_equal({"kind" => "item", "index" => 7, "strategy" => "center", "offset" => 2,
                  "strict" => true, "revision" => 1}, request)
    second = frame
    assert_equal request, second.dig("uniform", "command")
    refute report(first)
    assert_nil handle.snapshot
    report(second)
    refute frame.fetch("uniform").key?("command")
    handle.scroll_to_item(7, strategy: :center, offset: 2, strict: true)
    assert @session.busy?
    assert_equal 2, frame.dig("uniform", "command", "revision")
    handle.scroll_to_bottom
    assert_equal({"kind" => "bottom", "revision" => 3}, frame.dig("uniform", "command"))
    assert_raises(IndexError) { handle.scroll_to_item(100) }
  end

  def test_measurements_are_routed_to_live_handles_only
    handle = GPUI::UniformListScrollHandle.new
    wire = mount(track_scroll: handle, y_flipped: true)
    @session.start
    refute report(wire, owner: 95_000)
    assert_nil handle.snapshot
    report(wire)
    assert_equal 94, handle.logical_scroll_top_index
    assert handle.y_flipped?
    assert handle.scrollable?
    refute handle.scrolled_to_end?
    snapshot = handle.snapshot
    assert snapshot.frozen?
    assert_equal [91, 95], [snapshot.first, snapshot.limit]
    assert_equal 0.0, snapshot.row_y(94)
    assert_equal 60.0, snapshot.row_y(91)
    assert_raises(IndexError) { snapshot.row_y(95) }
    @session.close
    assert_nil handle.snapshot
    refute report(wire)
  end

  def test_duplicate_handles_do_not_alias_and_are_released_on_removal
    handle = GPUI::UniformListScrollHandle.new
    visible = GPUI.state(true)
    @session = GPUI::Session.new do |ui|
      if visible.value
        ui.uniform_list(count: 100, track_scroll: handle) { |row, _| row.text("Here") }
      else
        ui.text("Removed")
      end
    end
    frame
    other = GPUI::Session.new do |ui|
      ui.uniform_list(count: 100, track_scroll: handle) { |row, _| row.text("There") }
    end
    assert_raises(ArgumentError) { other.snapshot }
    other.close
    visible.value = false
    frame
    fresh = GPUI::Session.new do |ui|
      ui.uniform_list(count: 2, track_scroll: handle) { |row, _| row.text("Reused") }
    end
    assert_equal 2, JSON.parse(fresh.snapshot).dig("children", 0, "count")
  ensure
    other&.close
    fresh&.close
  end

  def test_first_prepaint_can_request_a_current_decoration_without_a_snapshot_roundtrip
    calls = []
    decoration = GPUI::UniformListDecoration.new do |draw, viewport|
      calls << viewport.logical_scroll_top_index
      draw.rect(0, viewport.row_y(viewport.first), viewport.width, 2, fill: "#265fa8")
    end
    wire = mount(decoration: decoration)
    @session.start
    assert_equal true, wire.dig("uniform", "decoration")
    assert_empty calls
    drawing = JSON.parse(@session.uniform_decoration(wire.fetch("id"), wire.fetch("generation"),
                                                     wire.dig("uniform", "owner"), geometry(wire)))
    assert_equal [5], calls
    assert_equal "canvas", drawing.fetch("kind")
    assert_equal [240.0, 80.0], drawing.values_at("width", "height")
    assert_equal 0x265fa8, drawing.dig("shapes", 0, "color")
    refute report(wire)
    refute @session.busy?
  end

  def test_invalid_combinations_are_rejected_before_native_work
    handle = GPUI::UniformListScrollHandle.new
    [ {sizing: :expand}, {horizontal_sizing: :free}, {y_flipped: 1}, {track_scroll: 1},
      {decoration: 1}, {width_from_item: -1}, {width_from_item: 5}, {width_from_item: 0.0},
      {track_scroll: handle, scroll_to: 2} ].each do |options|
      assert_raises(ArgumentError, TypeError, IndexError) do
        GPUI.build { |ui| ui.uniform_list(count: 5, **options) { |row, _| row.text("x") } }
      end
    end
    [ {strategy: :bad}, {offset: -1}, {offset: 512}, {offset: nil}, {strict: "true"} ].each do |options|
      assert_raises(ArgumentError, TypeError) { handle.scroll_to_item(1, **options) }
    end
    [-1, 10_000_000, 0.5].each { |index| assert_raises(IndexError) { handle.scroll_to_item(index) } }
    assert_raises(ArgumentError) { GPUI::UniformListDecoration.new }
  end

  def test_legacy_scroll_to_remains_available
    wire = mount(scroll_to: 19, scroll_revision: 42)
    assert_equal [19, 42], wire.values_at("scroll_to", "scroll_revision")
    refute wire.key?("uniform")
  end

  def test_demo_drives_real_requests_without_faking_observations
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/native_uniform.rb", __dir__))
    config = -> { JSON.parse(driver.snapshot).fetch("children").find { |node| node["kind"] == "list" }.fetch("uniform") }
    assert driver.text?("Waiting for native layout")
    driver.press("Center 50,000")
    assert_equal [49_999, "center", true], config.call.fetch("command").values_at("index", "strategy", "strict")
    driver.press("Keep two above")
    assert_equal 2, config.call.dig("command", "offset")
    driver.press("Flip order")
    assert config.call.fetch("y_flipped")
    driver.press("Bottom")
    assert_equal "bottom", config.call.dig("command", "kind")
    driver.list_item(9).press("Record 10")
    assert driver.text?("Selected record 10")
  ensure
    driver&.close
  end

  private

  # A wire fixture tests stale routing and Ruby consumption, not native rendering.
  def geometry(wire)
    flipped = wire.dig("uniform", "y_flipped")
    data = {first: flipped ? 91 : 5, limit: flipped ? 95 : 9, count: 100, row_height: 20.0,
            width: 240.0, height: 80.0, offset_x: 0.0, offset_y: -100.0, content_width: 240.0,
            content_height: 2_000.0, y_flipped: flipped, scrollable: true, scrolled_to_end: false}
    JSON.generate(data)
  end

  def report(wire, owner: wire.dig("uniform", "owner"))
    @session.uniform_snapshot(wire["id"], wire["generation"], owner, wire.dig("uniform", "command", "revision"),
                              geometry(wire))
  end
end
