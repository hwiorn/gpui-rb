require "minitest/autorun"
require "gpui"

class WindowTest < Minitest::Test
  def test_invalid_settings_before_loading_native_code
    assert_raises(TypeError) { GPUI.run(size: [10]) {} }
    assert_raises(TypeError) { GPUI.run(size: ["20", 10]) {} }
    assert_raises(ArgumentError) { GPUI.app(size: [10, 0]) {} }
    assert_raises(TypeError) { GPUI.run(resizable: 1) {} }
    assert_raises(TypeError) { GPUI.app(fullscreen: :yes) {} }
  end

  def test_window_snapshot
    frame = GPUI::Session.new(title: "Editor", size: [800, 600], resizable: false, fullscreen: true) {}
    assert_equal({ "title" => "Editor", "size" => [800, 600], "resizable" => false, "fullscreen" => true },
                 JSON.parse(frame.snapshot).fetch("window"))
  end
end
