# frozen_string_literal: true

require "gpui"

heights = Array.new(40) { |i| 30 + (i % 5) * 10 }
viewport = 380
maximum = heights.sum - viewport
offset = GPUI.state(maximum)
target = GPUI.state(39)
revision = GPUI.state(0)
GPUI.run(title: "Bottom-aligned list", size: [400, 500]) do |ui|
  fraction = offset.value.to_f / maximum
  thumb = [viewport * viewport / heights.sum, 30].max
  ui.column(gap: 6, style: GPUI.style(padding: 12)) do |page|
    page.text(format("Row offset: %d / max: %d | fraction: %.3f", offset.value, maximum, fraction))
    page.text(fraction > 1 ? "Thumb is off track" : "Thumb is within track",
              style: GPUI.style(color: fraction > 1 ? "#CC0000" : "#008800"))
    page.row(gap: 6) do |controls|
      controls.button("Top") { target.value = 0; offset.value = 0; revision.value += 1 }
      controls.button("Bottom") { target.value = 39; offset.value = maximum; revision.value += 1 }
    end
    page.row do |body|
      body.list(count: 40, width: 364, height: viewport, alignment: :bottom, scroll_to: target.value,
                scroll_revision: revision.value,
                on_scroll: ->(first, limit) { offset.value = limit == 40 ? maximum : heights.take(first).sum }) do |row, index|
        style = GPUI.style(height: heights.fetch(index), align: :center, padding_x: 12,
                           background: index.even? ? "#FAFAFA" : "#FFFFFF")
        row.row(style:) { |cell| cell.text("Item #{index}") }
      end
      body.canvas(width: 12, height: viewport) do |paint|
        paint.rect(0, 0, 12, viewport, fill: "#E0E0E0")
        paint.rect(0, (viewport - thumb) * fraction, 12, thumb, fill: fraction > 1 ? "#CC0000" : "#888888")
      end
    end
  end
end
