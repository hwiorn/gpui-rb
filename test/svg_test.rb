require "gpui"
require "minitest/autorun"
require "tempfile"

class SvgTest < Minitest::Test
  def snapshot(markup)
    Tempfile.create(["local", ".svg"]) do |f|
      f.write(markup)
      f.flush
      session = GPUI::Session.new { |ui| ui.svg(f.path, style: GPUI.style(width: 24)) }
      JSON.parse(session.snapshot).fetch("children").first
    end
  end

  def test_local
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><path d="M0 0 L4 4" stroke="#123456"/></svg>'
    result = snapshot(svg)
    assert_equal "svg", result["kind"]
    assert_equal svg, result["source"]
    assert_equal 24, result.dig("style", "width")
  end

  def test_external_content
    assert_raises(ArgumentError) { snapshot('<svg viewBox="0 0 999999 999999"/>') }
    ['<svg width="10" height="10"><image href="file:///tmp/test.png"/></svg>', '<svg width="10" height="10"><script/></svg>',
     '<svg width="10" height="10"><rect fill="url(https://example.org)"/></svg>', '<svg width="10" height="10"><style/></svg>',
     '<!DOCTYPE svg><svg/>', '<svg width="10" height="10">', '<svg width="10" height="10"><use href="test.svg"/></svg>'].each do |data|
      assert_raises(ArgumentError) { snapshot(data) }
    end
  end
end
