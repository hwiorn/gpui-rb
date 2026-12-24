# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class InventoryTest < Minitest::Test
  def setup
    original = GPUI.method(:run)
    render = nil
    GPUI.define_singleton_method(:run) { |**_, &block| render = block }
    load File.expand_path("../examples/inventory.rb", __dir__)
    @render = render
  ensure
    GPUI.define_singleton_method(:run, original)
  end

  def nodes(type)
    all = []
    visit = lambda do |node|
      all << node if node.is_a?(type)
      node.children.each(&visit) if node.is_a?(GPUI::Layout)
    end
    visit.call(GPUI.build(&@render))
    all
  end

  def press(label)
    nodes(GPUI::Button).find { |node| node.label == label }.click
  end

  def enter(input, text)
    input.state.value = text
    input.on_change&.call(text)
  end

  def test_search_sort_and_edit
    press("Stock")
    table = nodes(GPUI::VirtualTable).first
    table.activation.call(1)
    sku = nil
    table.model.each_range(1, 2) { |_, cells| sku = cells.first }
    enter(nodes(GPUI::Input).first, sku)
    assert_equal 1, nodes(GPUI::VirtualTable).first.model.count
    enter(nodes(GPUI::Input).last, "-1")
    press("Save stock")
    assert nodes(GPUI::Text).any? { |node| node.content.include?("0 to 99999") }
    enter(nodes(GPUI::Input).last, "48")
    press("Save stock")
    nodes(GPUI::VirtualTable).first.model.each_range(0, 1) do |_, cells|
      assert_equal sku, cells.first
      assert_includes cells, "48"
    end
    enter(nodes(GPUI::Input).first, "no such item")
    assert_empty nodes(GPUI::VirtualTable)
    press("Reset")
    assert_equal 100_000, nodes(GPUI::VirtualTable).first.model.count
  end
end
