# frozen_string_literal: true

require "gpui"

# @type var alignments: Array[GPUI::text_alignment]
alignments = [:left, :center, :right]

# @type var selected: GPUI::State[GPUI::text_alignment]
selected = GPUI.state(alignments.fetch(0))

GPUI.run(title: "Alignment and decoration", size: [800, 580]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    alignments.each do |alignment|
      page.text("Text #{alignment}", style: GPUI.style(text_align: alignment))
    end
    alignments.each do |alignment|
      page.text("Text #{alignment} (underline)", style: GPUI.style(text_align: alignment, decoration: :underline))
    end
    alignments.each do |alignment|
      page.text("Text #{alignment} (strike)", style: GPUI.style(text_align: alignment, decoration: :strikethrough))
    end
    page.row(style: GPUI.style(justify: :between)) do |row|
      row.text("A long non-wrapping text aligned to center",
               style: GPUI.style(width: 400, text_align: :center, line_clamp: 1, overflow: :hidden,
                                 border: "#265fa8", padding: 6))
      row.text("100%", style: GPUI.style(width: 128, text_align: :right, border: "#265fa8", padding: 6))
    end
    page.interactive_text(size: 16) do |line|
      line.span("Align the sample: ")
      line.link("Left") { selected.value = :left }
      line.span("  ·  ")
      line.link("Center") { selected.value = :center }
      line.span("  ·  ")
      line.link("Right") { selected.value = :right }
    end
    page.text("Alignment preview", style: GPUI.style(text_align: selected.value, background: "#f1f3f4", padding: 6))
    page.rich_text(size: 24) do |line|
      line.span("A", weight: :bold)
      line.span("B")
      line.span("C", italic: true)
      line.span("D")
    end
  end
end
