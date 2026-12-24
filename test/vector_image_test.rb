require "gpui"
require "minitest/autorun"
require "tempfile"

class VectorImageTest < Minitest::Test
  def vector(xml)
    Tempfile.create(["vector", ".svg"]) do |file|
      file.write(xml)
      file.flush
      session = GPUI::Session.new { |ui| ui.vector_image(file.path, style: GPUI.style(height: 48)) }
      JSON.parse(session.snapshot).fetch("children").first
    end
  end

  def test_transformed_path
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><g transform="translate(2 3)"><path transform="scale(2)" d="M0 0 C1 2 3 4 5 6Z" fill="#265fa8"/></g></svg>'
    node = vector(%(<?xml version="1.0" encoding="UTF-8"?>#{svg}))
    assert_equal "svg", node["kind"]
    assert_equal svg, node["source"]
    assert_equal 48, node.dig("style", "height")
  end

  def test_bounds_and_encoding
    svg = '<svg width="16" height="16"/>'
    assert_raises(ArgumentError) { vector(%(<?xml version='1.0"?>#{svg})) }
    assert_raises(ArgumentError) { vector(%(<?xml version="1.0" encoding="utf-16"?>#{svg})) }
    assert_raises(ArgumentError) { vector(svg + " " * 262_144) }
  end

  def test_reject_references
    ["<?xml-stylesheet href='test.css'?>", "<!DOCTYPE svg>", "<image href='test.png'/>",
     "<path fill='url(test)'/>", "<use href='file:///tmp/test.svg'/>", "<script/>"].each do |body|
      assert_raises(ArgumentError) { vector("<svg viewBox='0 0 16 16'>#{body}</svg>") }
    end
  end
end
