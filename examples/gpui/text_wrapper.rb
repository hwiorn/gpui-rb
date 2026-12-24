# frozen_string_literal: true

require "gpui"

sample = "The longest word in many English dictionaries is pneumonoultramicroscopicsilicovolcanoconiosis. " \
         "Compare how a long word, wide characters (漢 · あ · 한), emoji 👩‍💻 and a URL " \
         "https://example.org/typography/wrapping?query=longwords&lines=3 fit at different widths. " \
         "Resize the window to see how the final visible word changes."
short = GPUI.style(border: "#b93a32", padding: 3, grow: 1, min_width: 0, truncate: true)
GPUI.run(title: "Wrapping and overflow", size: [800, 680]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    page.row do |row|
      row.text("Longer text in a flexible box", style: short)
      row.text("Short flex", style: short)
      row.text("A short text in a normal box", style: short)
    end
    page.text("ELLIPSIS: #{sample}", size: 18,
              style: GPUI.style(border: "#265fa8", truncate: true))
    page.text("ELLIPSIS 2 lines: #{sample}", size: 18,
              style: GPUI.style(border: "#265fa8", truncate: true, line_clamp: 2, overflow: :hidden))
    page.text("TRUNCATE: #{sample}", size: 18,
              style: GPUI.style(border: "#237b49", line_clamp: 1, overflow: :hidden))
    page.text("TRUNCATE 3 lines: #{sample}", size: 18,
              style: GPUI.style(border: "#237b49", line_clamp: 3, overflow: :hidden))
    page.text("NOWRAP: #{sample}", size: 18,
              style: GPUI.style(border: "#202124", overflow: :hidden, height: 28, wrap: false))
    page.text(sample, size: 18)
  end
end
