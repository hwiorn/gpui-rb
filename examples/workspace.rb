# frozen_string_literal: true

require "gpui"

dock = GPUI::Dock.new([["Market", "Summary"], ["Notes"]])
tick = GPUI.state(0)
notes = GPUI.state("")
quotes = GPUI::TableModel.new(["Symbol", "Simulated price"], count: 100_000) do |i|
  ["SIM#{i}", (100 + (i * 17 + tick.value) % 1000).to_s]
end

GPUI.run(title: "Simulated market", density: :compact) do |ui|
  ui.row(gap: 6) do |bar|
    bar.button("Next tick") { tick.value += 1 }
    bar.text("Tick #{tick.value}")
  end
  ui.dock(dock) do |pane, tab|
    case tab
    when "Market"
      pane.virtual_table(quotes, height: 360)
    when "Summary"
      pane.text("#{quotes.count} simulated instruments")
    when "Notes"
      pane.input(notes, multiline: true, placeholder: "Observations")
      pane.button("Clear notes") { notes.value = "" }
    end
  end
end
