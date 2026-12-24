# frozen_string_literal: true

require "gpui"

scroll = GPUI::UniformListScrollHandle.new
flipped = GPUI.state(false)
show_range = GPUI.state(false)
selected = GPUI.state(49_999)
marks = GPUI::UniformListDecoration.new do |draw, viewport|
  (viewport.first...viewport.limit).each do |index|
    y = viewport.row_y(index)
    if index == selected.value
      draw.rect(0, y, 4, viewport.row_height, fill: "#265fa8")
    elsif (index + 1) % 5 == 0
      draw.line(0, y, viewport.width, y, color: "#b8bec6")
    end
  end
end

range_label = GPUI::UniformListDecoration.interactive do |overlay, viewport|
  badge = GPUI.style(background: "#265fa8", color: "#ffffff", padding: 6, radius: 4)
  overlay.row(style: GPUI.style(justify: :end, padding: 6, width: viewport.width.to_i)) do |line|
    top = viewport.logical_scroll_top_index
    range = "#{viewport.first + 1}–#{viewport.limit}"
    line.button("Records #{range} · Select #{top + 1}", style: badge) { selected.value = top }
  end
end

GPUI.run(title: "Record browser", size: [620, 520]) do |ui|
  ui.text("250,000 records", size: 22, weight: :bold)
  ui.row(gap: 6, style: GPUI.style(wrap: true)) do |bar|
    bar.button("Center 50,000") do
      selected.value = 49_999
      scroll.scroll_to_item(selected.value, strategy: :center, strict: true)
    end
    bar.button("Keep two above") do
      scroll.scroll_to_item(selected.value, strategy: :top, offset: 2, strict: true)
    end
    bar.button("Bottom") { scroll.scroll_to_bottom }
    bar.button("Flip order") { flipped.value = !flipped.value }
    bar.button(show_range.value ? "Row marks" : "Range label") { show_range.value = !show_range.value }
  end
  ui.text("Selected record #{selected.value + 1}")
  if (viewport = scroll.snapshot)
    ui.text("Top record #{viewport.logical_scroll_top_index + 1} · #{viewport.limit - viewport.first} visible")
  else
    ui.text("Waiting for native layout")
  end
  ui.uniform_list(count: 250_000, height: 336, row_height: :auto, track_scroll: scroll,
                  decoration: show_range.value ? [marks, range_label] : marks,
                  y_flipped: flipped.value, width_from_item: 249_999, sizing: :infer,
                  horizontal_sizing: :unconstrained) do |row, index|
    row.row(gap: 12, style: GPUI.style(align: :center)) do |line|
      line.button("Record #{index + 1}", style: GPUI.style(width: 160)) { selected.value = index }
      line.text("Batch #{index / 100 + 1} · Sample #{index % 100 + 1}")
    end
  end
end
