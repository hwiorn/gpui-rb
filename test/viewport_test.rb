# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ViewportTest < Minitest::Test
  def test_reactive_viewport_keeps_a_scrollable_minimum_size
    size = GPUI::Viewport.new(840, 620)
    initial = size.size
    driver = GPUI::Testing::Driver.new(size: initial, on_resize: size.on_resize) do |ui|
      ui.viewport(size, min_width: 640, min_height: 360, gap: 5) do |pane, width, height|
        pane.text("#{width}x#{height}")
      end
    end
    assert driver.text?("840x620")
    assert driver.resize(320, 250).text?("640x360")
    assert_equal [320, 250], size.size
    assert_equal [840, 620], initial
    assert_predicate initial, :frozen?
    scroll = JSON.parse(driver.snapshot).fetch("children").first
    assert_equal %w[scroll both], scroll.values_at("kind", "axis")
    assert_equal [320, 250], scroll.fetch("style").values_at("width", "height")
    area = scroll.fetch("children").first
    assert_equal [640, 360], area.fetch("style").values_at("width", "min_height")
    assert_equal 5, area.fetch("gap")
    assert driver.resize(1120, 920).text?("1120x920")
  ensure
    driver&.close
  end

  def test_viewport_validates_dimensions_and_limits_transient_minimized_sizes
    assert_raises(ArgumentError) { GPUI::Viewport.new(0, 50) }
    view = GPUI::Viewport.new(1024, 600)
    view.on_resize.call(0, 0)
    assert_equal [1, 1], view.size
    assert_raises(TypeError) { view.on_resize.call(1.5, 50) }
    assert_equal [1, 1], view.size
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.viewport(view, min_width: -1) {} }
      assert_raises(ArgumentError) { ui.viewport(view) }
      assert_raises(TypeError) { ui.viewport([640, 400]) {} }
    end
  end

  def test_compact_desktop_templates_reflow_after_a_real_resize_callback
    %w[inventory studio market].each do |name|
      app = GPUI::Testing::Driver.load(File.expand_path("../examples/#{name}.rb", __dir__))
      begin
        resized = JSON.parse(app.resize(760, 480).snapshot).fetch("children").first
        assert_equal %w[scroll both], resized.values_at("kind", "axis"), name
        assert_equal [760, 480], resized.fetch("style").values_at("width", "height"), name
        tree = ->(node) { [node] + node.fetch("children", []).flat_map { |child| tree.call(child) } }
        nodes = tree.call(resized)
        if name == "studio"
          editor = nodes.find { |node| node["line_numbers"] }
          assert_equal 7, editor.fetch("visible_lines")
        elsif name == "inventory"
          table = nodes.find { |node| node["kind"] == "virtual_table" }
          assert_equal 240, table.fetch("height")
        end
      ensure
        app.close
      end
    end
  end
end
