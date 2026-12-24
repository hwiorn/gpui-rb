require "minitest/autorun"
require "gpui"

class WindowsTest < Minitest::Test
  def test_isolated_routes_and_close
    calls = []
    app = GPUI::Windows.new
    2.times do |index|
      app.window(title: "Window #{index}") { |ui| ui.button("Record") { calls << index } }
    end
    assert_equal ["Window 0", "Window 1"], app.frames.map { |s| JSON.parse(s).dig("window", "title") }
    app.open(42, 1)
    app.open(41, 0)
    app.fetch(42).snapshot(0)
    app.close(42)
    assert_raises(KeyError) { app.fetch(42) }
    app.fetch(41).snapshot(0)
    assert_equal [1, 0], calls
    app.close(41)
    assert_raises(KeyError) { app.fetch(41) }
  end

  def test_reject_empty_and_invalid
    assert_raises(ArgumentError) { GPUI.windows {} }
    assert_raises(ArgumentError) { GPUI.windows { |app| app.window } }
    assert_raises(TypeError) { GPUI.windows { |app| app.window(title: 2) {} } }
  end
end
