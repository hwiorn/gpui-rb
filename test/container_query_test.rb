# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ContainerQueryTest < Minitest::Test
  def teardown
    @app&.close
    @session&.close
  end

  def test_content_is_chosen_by_allocated_box_not_window_size
    measured = []
    picked = GPUI.state("None")
    @app = GPUI::Testing::Driver.new(size: [900, 600]) do |ui|
      ui.text("Picked: #{picked.value}")
      ui.container_query(height: 120) do |box, width, height|
        measured << [width, height]
        box.row do |row|
          row.text(width < 280 ? "Small" : "Large")
          row.button("Pick") { picked.value = "#{width} x #{height}" }
        end
      end
    end
    assert_empty measured
    wire = JSON.parse(@app.snapshot).fetch("children").last
    assert_equal ["container_query", nil, 120], wire.values_at("kind", "width", "height")
    assert @app.measure_container(width: 260, height: 120).text?("Small")
    assert @app.measure_container(width: 280, height: 108).text?("Large")
    refute @app.text?("Small")
    assert @app.press("Pick").text?("Picked: 280 x 108")
    assert_equal [[260, 120], [280, 108]], measured
  end

  def test_query_and_list_indexes_are_independent
    @app = GPUI::Testing::Driver.new do |ui|
      ui.container_query(width: 240) { |box, w, h| box.text("#{w} by #{h}") }
      ui.list(count: 1) { |row, i| row.text("Item #{i}") }
      ui.container_query { |box, w, h| box.text("Second #{w} by #{h}") }
    end
    @app.measure_container(width: 0, height: 0).list_item(0)
    @app.measure_container(width: 100, height: 40, query: 1)
    assert_equal ["0 by 0", "Item 0", "Second 100 by 40"], @app.texts
    assert_raises(IndexError) { @app.measure_container(width: 5, height: 2, query: -1) }
    assert_raises(IndexError) { @app.measure_container(width: 5, height: 2, query: 2) }
    assert_raises(ArgumentError) { @app.measure_container(width: 5.2, height: 2) }
    refute @app.closed?
  end

  def test_remeasurement_retires_old_buttons_and_frame_generation
    clicks = []
    @session = GPUI::Session.new do |ui|
      ui.list(count: 2) { |row, i| row.text(i.to_s) }
      ui.container_query { |box, w, _| box.button("Use #{w}") { clicks << w } }
    end
    generation = JSON.parse(@session.snapshot).dig("children", 1, "generation")
    assert_raises(IndexError) { @session.container_content(0, generation, 80, 40) }
    assert_raises(IndexError) { @session.list_items(1, generation, 0, 1) }
    assert_raises(IndexError) { @session.container_content(-1, generation, 80, 40) }
    assert_raises(ArgumentError) { @session.container_content(1, generation, 80, -1) }
    first = JSON.parse(@session.container_content(1, generation, 80, 40)).fetch("id")
    assert_equal first, JSON.parse(@session.container_content(1, generation, 80, 40)).fetch("id")
    second = JSON.parse(@session.container_content(1, generation, 120, 40)).fetch("id")
    refute_equal first, second
    @session.snapshot(first)
    assert_empty clicks
    assert_nil @session.container_content(1, generation, 120, 40)
  end

  def test_remeasurement_updates_only_live_dependencies
    small = GPUI.state("Small")
    big = GPUI.state("Large")
    @session = GPUI::Session.new do |ui|
      ui.container_query { |box, width, _| box.text((width < 200 ? small : big).value) }
    end
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    @session.start
    @session.container_content(0, generation, 100, 70)
    @session.container_content(0, generation, 300, 70)
    small.value = "Not visible"
    assert_nil @session.poll
    big.value = "Changed"
    refute_nil @session.poll
    @session.close
    big.value = "Closed"
    refute @session.busy?
  end

  def test_recursive_callbacks_are_rejected_without_poisoning_future_queries
    recurse = true
    generation = nil
    @session = GPUI::Session.new do |ui|
      ui.container_query do |box, width, height|
        @session.container_content(0, generation, width, height) if recurse
        box.text("Recovered")
      end
    end
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    error = assert_raises(RuntimeError) { @session.container_content(0, generation, 70, 20) }
    assert_match(/recursive/, error.message)
    recurse = false
    assert_equal "Recovered", JSON.parse(@session.container_content(0, generation, 70, 20)).fetch("content")
  end

  def test_stale_result_is_ignored_if_render_replaced_the_frame
    @session = GPUI::Session.new do |ui|
      ui.container_query do |box|
        @session.snapshot
        box.text("Retired")
      end
    end
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    assert_nil @session.container_content(0, generation, 70, 20)
  end

  def test_rejects_invalid_sizing_and_invalid_lazy_children
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.container_query } }
    [0, -1, 0.25, false, 65_536].each do |n|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.container_query(width: n) {} } }
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.container_query(height: n) {} } }
    end
    @session = GPUI::Session.new do |ui|
      ui.container_query {}
      ui.container_query { |box| box.text("One"); box.text("Two") }
      ui.container_query do |box|
        box.scroll(height: 80, handle: GPUI::ScrollHandle.new) do |pane|
          pane.scroll_anchor(GPUI::ScrollHandle.new.anchor) { |inner| inner.text("Wrong handle") }
        end
      end
    end
    generation = JSON.parse(@session.snapshot).dig("children", 0, "generation")
    [0, 2].each { |i| assert_raises(ArgumentError) { @session.container_content(i, generation, 100, 40) } }
    tree = JSON.parse(@session.container_content(1, generation, 100, 40))
    assert_equal %w[One Two], tree.fetch("children").map { |node| node.fetch("content") }
  end

  def test_example_switches_between_adaptive_and_constrained_modes
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/container_query.rb", __dir__))
    assert @app.measure_container(width: 560, height: 160).text?("Delivery overview")
    @app.press("Limit width")
    assert @app.measure_container(width: 230, height: 160).text?("Delivery")
    @app.press("Track parcel")
    assert @app.text?("Arriving Friday")
  end
end
