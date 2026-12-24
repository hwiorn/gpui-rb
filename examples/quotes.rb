# frozen_string_literal: true

require "gpui"

selected = GPUI.state(0)
opened = GPUI.state("None")
quotes = GPUI::TableModel.new(["Symbol", "Sector", "Price", "Change"], count: 100_000) do |i|
  sector = i.even? ? "Technology" : "Energy"
  cents = 1_000 + (i * 73) % 90_000
  [format("SIM%05d", i), sector, format("%.2f", cents / 100.0), format("%+.2f%%", (i % 201 - 100) / 100.0)]
end

GPUI.run(title: "Simulated quotes", density: :compact) do |ui|
  ui.column(gap: 6) do |panel|
    panel.text("Arrows move the selection. Enter, Space or click opens a symbol.")
    panel.virtual_table(quotes, selected: selected, widths: [110, nil, 100, 100],
                        alignments: [:left, :left, :right, :right]) do |index|
      opened.value = format("SIM%05d", index)
    end
    panel.text(format("Selected: SIM%05d   Opened: %s", selected.value, opened.value))
  end
end
