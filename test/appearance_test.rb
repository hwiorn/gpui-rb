require "minitest/autorun"
require "gpui"

class AppearanceTypeTest < Minitest::Test
  def test_false_is_not_a_missing_appearance
    GPUI.build do |ui|
      assert_raises(TypeError) { ui.button("bad", appearance: false) {} }
      assert_empty ui.children
    end
  end
end

class AppearanceTest < Minitest::Test
  def test_content_does_not_replace_click
    clicks = 0
    scene = GPUI::Session.new do |ui|
      ui.button("Power", appearance: ->(face) { face.text("ON") }) { clicks += 1 }
    end
    button = JSON.parse(scene.snapshot).fetch("children").first
    assert_equal "Power", button.fetch("label")
    assert_equal "ON", button.dig("appearance", "children", 0, "content")
    scene.snapshot(button.fetch("id"))
    assert_equal 1, clicks
  end

  def test_no_nested_controls
    assert_raises(ArgumentError) do
      GPUI.build do |ui|
        ui.button("A", appearance: ->(face) { face.row { |row| row.button("B") {} } }) {}
      end
    end
  end

  def test_app_is_a_shortcut
    assert GPUI.respond_to?(:app)
    assert_raises(ArgumentError) { GPUI.app }
  end
end
