# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class ShowcaseTest < Minitest::Test
  def example(name)
    original = GPUI.method(:run)
    render = nil
    GPUI.define_singleton_method(:run) { |**_, &block| render = block }
    load File.expand_path("../examples/#{name}.rb", __dir__)
    @render = render
    rebuild
  ensure
    GPUI.define_singleton_method(:run, original)
  end

  def rebuild
    @nodes = leaves(GPUI.build(&@render))
  end

  def leaves(node)
    return leaves(node.child) if node.is_a?(GPUI::Interactive)
    return [node] unless node.is_a?(GPUI::Layout)

    node.children.flat_map { |child| leaves(child) }
  end

  def press(*keys)
    keys.each do |key|
      button = @nodes.grep(GPUI::Button).find { |node| node.label == key }
      assert button, "Missing button #{key}"
      button.click
      rebuild
    end
    @nodes.grep(GPUI::Text).max_by(&:size).content
  end

  def test_calculator
    example("calculator")
    assert_equal "15", press("1", "2", "+", "3", "=")
    assert_equal "10", press("-", "5", "=")
    assert_equal "20", press("*", "2", "=")
    assert_equal "2.5", press("/", "8", "=")
    assert_equal "Error", press("/", "0", "=")
    assert_equal "7", press("7")
    assert_equal "0", press("C")
  end

  def test_market_and_notes
    example("workspace")
    model = @nodes.grep(GPUI::VirtualTable).first.model
    assert_equal 100_000, model.count
    rows = []
    model.each_range(0, 1) { |_, cells| rows << cells }
    @nodes.grep(GPUI::Input).first.state.value = "memo\n한글"
    press("Next tick")
    @nodes.grep(GPUI::VirtualTable).first.model.each_range(0, 1) { |_, cells| rows << cells }
    refute_equal rows.first, rows.last
    assert_equal "memo\n한글", @nodes.grep(GPUI::Input).first.state.value
    press("Clear notes")
    assert_empty @nodes.grep(GPUI::Input).first.state.value
  end
end
