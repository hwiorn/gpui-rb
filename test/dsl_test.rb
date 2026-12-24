require "minitest/autorun"
require "gpui"

class DslTest < Minitest::Test
  def test_nested_tree_and_callback
    count = GPUI.state(0)
    tree = GPUI.build do |ui|
      ui.column(gap: 8) do |col|
        col.text("한글", weight: :bold)
        col.row { |row| row.button("+") { count.value += 1 } }
      end
    end
    column = tree.children.fetch(0)
    assert_equal 8, column.gap
    label, row = column.children
    assert_equal "한글", label.content
    assert_equal :bold, label.weight
    assert_equal :row, row.kind
    assert_equal 0, count.value
    row.children.first.click
    assert_equal 1, count.value
    assert_raises(TypeError) { count.value = "bad" }
    assert_equal 1, count.value
    assert_predicate column.children, :frozen?
  end

  def test_invalid_arguments
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.button("no action") }
      assert_raises(ArgumentError) { ui.row }
      assert_raises(ArgumentError) { ui.text("x", wieght: :bold) }
      assert_raises(ArgumentError) { ui.text("x", weight: :huge) }
      assert_raises(TypeError) { ui.text(42) }
      assert_raises(TypeError) { ui.column(gap: "8") {} }
      assert_raises(ArgumentError) { ui.text("x", size: 0) }
    end
  end
end
