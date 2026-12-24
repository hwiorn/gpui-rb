require "minitest/autorun"
require "gpui"
require "json"

class NativeTest < Minitest::Test
  def test_click_rebuild
    n = 0
    session = GPUI::Session.new do |ui|
      ui.column(gap: 4) do |col|
        col.text(n.to_s, weight: :bold)
        col.button("+") { n += 1 }
      end
    end
    first = JSON.parse(session.snapshot)
    assert_equal "0", first.dig("children", 0, "children", 0, "content")
    GC.start
    id = first.dig("children", 0, "children", 1, "id")
    after = JSON.parse(session.snapshot(id))
    assert_equal "1", after.dig("children", 0, "children", 0, "content")
    assert_equal 1, n
    assert_raises(IndexError) { session.snapshot(999) }
  end

  def test_guards
    assert_raises(ArgumentError) { GPUI.run }
    assert_raises(TypeError) { GPUI.run(title: 1) {} }
    error = Thread.new { GPUI.run {} rescue $! }.value
    assert_instance_of ThreadError, error
  end
end
