require "minitest/autorun"
require "gpui"

class ControlsTest < Minitest::Test
  def test_lazy_bounds_navigation_and_selection
    reads = []
    selected = []
    model = GPUI::TableModel.new(["Price"], count: 100_001, page_size: 2) do |i|
      reads << i
      [i.to_s]
    end
    render = -> { GPUI.build { |ui| ui.table(model) { |i| selected << i } }.children.first }
    view = render.call
    assert_equal [0, 1], reads
    view.children[2].children.last.click
    assert_equal [1], selected
    view.children.last.children.last.click
    assert_equal 1, model.page
    model.page = 50_000
    page = render.call
    assert_equal [0, 1, 100_000], reads
    assert_equal 3, page.children.size
    page.children.last.children.first.click
    assert_equal 49_999, model.page
    assert_raises(IndexError) { model.page = 50_001 }
    assert_raises(IndexError) { model.page = -1 }
  end

  def test_empty_and_invalid_model
    empty = GPUI::TableModel.new(["Name"], count: 0) { flunk }
    GPUI.build { |ui| ui.table(empty) }
    assert_raises(ArgumentError) { GPUI::TableModel.new(["A"], count: 2, page_size: 0) {} }
    invalid = GPUI::TableModel.new(["A"], count: 1) { [] }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.table(invalid) } }
  end

  def test_controls
    enabled = GPUI.state(false)
    active = GPUI.state(0)
    render = lambda do
      GPUI.build do |ui|
        ui.checkbox("Enabled", enabled)
        ui.tabs(["A", "B"], active)
      end
    end
    box, tabs = render.call.children
    box.click
    tabs.children.last.click
    assert enabled.value
    assert_equal 1, active.value
    refute_equal box.label, render.call.children.first.label
    assert_raises(TypeError) { GPUI.build { |ui| ui.checkbox("Bad", active) } }
    active.value = -1
    assert_raises(IndexError) { render.call }
  end
end
