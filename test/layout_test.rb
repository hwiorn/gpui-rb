require "minitest/autorun"
require "gpui"

class LayoutTest < Minitest::Test
  def test_nested_layouts
    session = GPUI::Session.new do |ui|
      2.times do
        ui.scroll(height: 110) do |scroll|
          scroll.center do |center|
            center.grid(columns: 3, gap: 6) { |grid| grid.text("item") }
          end
        end
      end
    end
    first, second = JSON.parse(session.snapshot).fetch("children")
    assert_equal "scroll", first.fetch("kind")
    refute_equal first.fetch("id"), second.fetch("id")
    assert_equal 110, first.dig("style", "height")
    center = first.fetch("children").first
    assert_equal "center", center.fetch("kind")
    grid = center.fetch("children").first
    assert_equal "grid", grid.fetch("kind")
    assert_equal 3, grid.fetch("columns")
    assert_equal 6, grid.fetch("gap")
    assert_equal "item", grid.dig("children", 0, "content")
    assert_equal first, JSON.parse(session.snapshot).fetch("children").first
  end

  def test_invalid_layouts
    GPUI.build do |ui|
      assert_raises(ArgumentError) { ui.scroll(height: 0) {} }
      assert_raises(ArgumentError) { ui.grid(columns: 0) {} }
      assert_raises(ArgumentError) { ui.grid(columns: 65_536) {} }
      assert_raises(ArgumentError) { ui.center }
    end
  end
end
