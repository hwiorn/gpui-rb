# frozen_string_literal: true

require "gpui"

# Generate only requested rows. Each quote is reproducible across scrolls.
headers = ["ID", "SYMBOL", "NAME", "LAST DONE", "PREV CLOSE", "OPEN", "LOW", "HIGH", "TTM",
           "MARKET CAP", "FLOAT CAP", "TURNOVER", "VOLUME", "TURNOVER RATIO", "PE", "PB",
           "EPS", "SHARES", "DIVIDEND", "YIELD", "DIVIDEND PER SHARE", "DIVIDEND DATE",
           "DIVIDEND PAYMENT", "TIMESTAMP"]
widths = [64, 84, 176, 100, 106, 80, 80, 80, 60, 118, 100, 120, 100, 152, 64, 64, 64, 96, 100, 80, 168, 135, 164, 120]
total = 10_000
target = GPUI.state(0)
revision = GPUI.state(0)
view = GPUI::Viewport.new(1280, 1000)
GPUI.run(title: "Market data", size: view.size, on_resize: view.on_resize) do |ui|
  width, height = view.size
  ui.column(gap: 8, style: GPUI.style(padding: 12)) do |page|
    page.row(gap: 12, style: GPUI.style(align: :center)) do |bar|
      bar.text("Total #{total} items", weight: :bold)
      bar.slider("Jump to row", target, min: 0, max: total - 1, width: 240)
      bar.button("First") { target.value = 0; revision.value += 1 }
      bar.button("Last") { target.value = total - 1; revision.value += 1 }
    end
    page.scroll(axis: :horizontal, width: [width - 24, 1].max, height: [height - 80, 60].max) do |pane|
      pane.column(style: GPUI.style(width: widths.sum, min_width: widths.sum)) do |table|
        table.row(style: GPUI.style(background: "#F0F0F0", padding_y: 4)) do |head|
          headers.each_with_index do |name, i|
            head.text(name, size: 12, style: GPUI.style(width: widths.fetch(i), color: "#555555"))
          end
        end
        table.uniform_list(count: total, width: widths.sum, height: (height - 120).clamp(28, 4096),
                           row_height: 28, scroll_to: target.value, scroll_revision: revision.value) do |line, i|
          id = i + 1
          previous = 100.0 + i % 100
          change = ((i * 17) % 101 - 50) / 10.0
          price = previous + change
          volume = 1 + i % 98
          shares = 100 + i % 800
          dividend = (1 + i % 25) / 10.0
          cells = [id.to_s, format("Q%05d", id), "Company #{id}", format("%.2f", price),
                   format("%.2f", previous), format("%.2f", previous + change / 2),
                   format("%.2f", [previous, price].min - 1), format("%.2f", [previous, price].max + 1),
                   (i % 10).to_s, format("%.2f M", price * shares), format("%.2f M", price * shares * 0.9),
                   format("%.2f M", price * volume), "#{volume} M", format("%.2f%%", 100.0 * volume / shares),
                   format("%.2f", price / 5), format("%.2f", price / 35), "5.00", "#{shares} M",
                   format("%.2f M", dividend * shares), format("%.2f%%", dividend * 100 / price),
                   format("%.2f", dividend), format("2026-%02d-15", i % 12 + 1),
                   format("%.2f M", dividend * shares / 4), format("09:%02d:%02d", i / 60 % 60, i % 60)]
          line.row(style: GPUI.style(height: 28, align: :center, background: i.even? ? "#FFFFFF" : "#FAFAFA")) do |row|
            cells.each_with_index do |value, column|
              color = column == 3 ? (change.negative? ? "#AF2828" : "#007744") : "#202124"
              row.text(value, size: 13, style: GPUI.style(width: widths.fetch(column), color: color))
            end
          end
        end
      end
    end
  end
end
