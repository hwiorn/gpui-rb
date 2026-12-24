# frozen_string_literal: true

require "gpui"
require "minitest/autorun"

class NativeInlineLayoutTest < Minitest::Test
  # allium:GPUI/ScopeText
  def test_crossing_font_and_highlight_ranges_split_at_both_boundaries
    %i[default highlights runs].each do |mode|
      node = GPUI.build do |ui|
        ui.rich_text(mode:) do |line|
          line.span("éAB", italic: true)
          line.span("C")
          line.font_family(2...5, "Courier")
          line.highlight(0...3, background: "#123456")
          line.run(3...5, weight: :bold)
        end
      end.children.first
      assert_equal %w[é A B C], node.spans.map(&:content)
      assert_equal [nil, "Courier", "Courier", "Courier"], node.spans.map(&:font)
      assert_equal [true, true, true, false], node.spans.map(&:italic)
      assert_equal [0x123456, 0x123456, nil, nil], node.spans.map(&:background)
      assert_equal %i[normal normal bold bold], node.spans.map(&:weight)
      assert_predicate node.spans.last.content, :frozen?
    end
  end

  # allium:GPUI/ScopeText
  def test_range_validation
    [0...1, 1...3, 0..2, 0...0, -1...3, 0...9, 0...2].each do |range|
      assert_raises(ArgumentError) do
        GPUI.build { |ui| ui.rich_text { |r| r.span("e\u0301x"); r.highlight(range, color: "#112233") } }
      end
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.rich_text { |r| r.span("abc"); r.font_family(1...3, "A"); r.font_family(0...2, "B") } }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.rich_text { |r| r.span("abc"); r.run(0...2, color: "invalid") } }
    end
  end

  # allium:GPUI/ScopeText
  def test_query_guard_and_grapheme_validation
    seen = []
    text = "e\u0301x"
    session = GPUI::Session.new do |ui|
      ui.text_layout(text, id: "sample") do |layout|
        seen << layout
        assert_raises(ArgumentError) { layout.position_for_index(1) }
        assert_raises(ArgumentError) { layout.line_layout_for_index(9) }
        assert_raises(ArgumentError) { layout.index_for_position(Float::NAN, 0) }
      end
    end
    token = JSON.parse(session.snapshot).fetch("children").first.fetch("request")
    wire = JSON.generate(bounds: [0, 0, 1, 1], length: 4, line_height: 1, text:, wrapped_text: text,
                         lines: [], hits: [], positions: [], line_indices: [])
    session.report_text("sample", token, wire)
    assert_equal 1, seen.size
    assert_raises(RuntimeError) { seen.first.line_layouts }
    assert_raises(RuntimeError) { seen.first.position_for_index(0) }
    assert_raises(RuntimeError) { seen.first.index_for_position(0, 0) }
    assert_raises(RuntimeError) { seen.first.line_layout_for_index(0) }
  ensure
    session&.close
  end
end
