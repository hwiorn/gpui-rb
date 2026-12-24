# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class PortsDataTest < Minitest::Test
  def load_port(name)
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/#{name}.rb", __dir__))
  end

  def teardown
    @app&.close
  end

  def test_data_table
    app = load_port("data_table")
    assert_repeated_jump(app, "First", 0)
    assert app.text?("DIVIDEND PAYMENT")
    assert_operator app.snapshot.bytesize, :<, 30_000
    app.press("Last")
    app.list_item(9999)
    assert app.text?("10000")
    assert app.text?("Q10000")
  end

  def test_grid_layout
    app = load_port("grid_layout")
    app.resize(399, 500)
    assert app.text?("Header — 399")
    assert app.text?("Table of contents")
    narrow = app.snapshot
    app.resize(400, 500)
    assert app.text?("Header — 400")
    assert_equal 5, JSON.parse(app.snapshot).dig("children", 0, "columns")
    assert_equal 1, JSON.parse(narrow).dig("children", 0, "columns")
  end

  def test_list_example
    app = load_port("list_example")
    assert_repeated_jump(app, "Bottom", 39)
    app.press("Top")
    assert app.texts.any? { |t| t.include?("fraction: 0.000") }
    app.press("Bottom")
    assert app.texts.any? { |t| t.include?("fraction: 1.000") }
    app.list_item(39)
    assert app.text?("Item 39")
  end

  def test_scrollable
    app = load_port("scrollable")
    assert_includes app.snapshot, '"axis":"horizontal"'
    assert_includes app.snapshot, '"kind":"scroll"'
    assert app.text?("Scroll Horizontal")
    assert app.text?("Scroll Vertical")
  end

  def test_tree
    old = ENV["GPUI_TREE_DEPTH"]
    ENV["GPUI_TREE_DEPTH"] = "7"
    app = load_port("tree")
    assert_equal 8, app.snapshot.scan('"kind":"column"').length
  ensure
    ENV["GPUI_TREE_DEPTH"] = old
  end

  def test_uniform_list
    app = load_port("uniform_list")
    app.list_item(49).press("Item 50")
    assert app.text?("Clicked Item 50")
  end

  private

  def assert_repeated_jump(app, control, index)
    2.times do |i|
      app.press(control)
      node = JSON.parse(app.snapshot).fetch("children").first
      queue = [node]
      until (node = queue.shift).fetch("kind") == "list"
        queue.concat(node.fetch("children", []))
      end
      assert_equal index, node.fetch("scroll_to")
      assert_equal i + 1, node.fetch("scroll_revision")
    end
  end
end
