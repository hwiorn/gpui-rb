# frozen_string_literal: true

require "gpui"

run_width = GPUI.state("Waiting for shaped runs")
details = GPUI.state("Waiting for native layout")
status = GPUI.state("Move the pointer over the link.")
GPUI.run(title: "Native typography", size: [570, 380]) do |ui|
  ui.column(gap: 16, style: GPUI.style(padding: 16)) do |panel|
    panel.text("Native typography", id: "heading", size: 24, weight: :bold)
    panel.rich_text_layout(id: "runs", mode: :runs,
                           on_layout: ->(report) { run_width.value = format("Styled width: %.1f px", report.line_layouts.fetch(0).width) }) do |line|
      line.span("Run 1   Run 2")
      line.run(0...8, weight: :bold)
      line.highlight(0...8, background: "#DBE9FF")
      line.run(8...13, italic: true)
      line.font_family(8...13, "Courier")
    end
    panel.text(run_width.value)
    panel.text_layout("Measured text\nSecond line", id: "sample", size: 18,
                      highlights: [[0, 8, "#FFE4A4"]]) do |layout|
      point = layout.position_for_index(14)
      if point
        hit, = layout.index_for_position(point[0], point[1] + layout.line_height / 2)
        details.value = "#{layout.lines.size} lines · #{layout.length} bytes · hit #{hit}"
      end
    end
    panel.text(details.value)
    panel.interactive_text do |line|
      line.span("Inspect ")
      line.link("the highlighted text", tooltip: "Show the text length",
                on_hover: ->(active) { status.value = active ? "Link focused" : "Link left" }) do
        status.value = "Highlight: 8 bytes"
      end
    end
    panel.rich_text do |line|
      line.span("Link: ", weight: :bold)
      line.span(status.value)
    end
  end
end
