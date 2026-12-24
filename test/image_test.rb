require "gpui"
require "minitest/autorun"
require "tempfile"

class ImageTest < Minitest::Test
  def test_png
    Tempfile.create(["picture", ".png"]) do |file|
      file.binmode
      file.write("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=".unpack1("m0"))
      file.flush
      style = GPUI.style(width: 16, height: 16)
      session = GPUI::Session.new do |ui|
        ui.button("icon", appearance: ->(box) { box.image(file.path, style: style) }) {}
      end
      image = JSON.parse(session.snapshot).dig("children", 0, "appearance", "children", 0)
      assert_equal "image", image.fetch("kind")
      assert_equal File.expand_path(file.path), image.fetch("path")
      assert_equal 16, image.dig("style", "width")
    end
  end

  def test_jpeg_and_invalid
    Tempfile.create(["picture", ".JPG"]) do |file|
      GPUI.build do |ui|
        assert_raises(ArgumentError) { ui.image("https://example.com/pic.png") }
        assert_raises(ArgumentError) { ui.image(file.path) }
        assert_raises(ArgumentError) { ui.image(__FILE__) }
        assert_raises(TypeError) { ui.image(23) }
        file.binmode
        file.write("\xFF\xD8\xFF\xE0\x00\x10JFIF\x00".b)
        file.flush
        assert_instance_of GPUI::Image, ui.image(file.path)
      end
    end
  end
end
