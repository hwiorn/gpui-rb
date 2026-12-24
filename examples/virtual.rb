require "gpui"

quotes = GPUI::TableModel.new(["ID", "Amount"], count: 100_000) do |i|
  [i.to_s, (i * 17).to_s]
end
GPUI.run(title: "Virtual table") { |ui| ui.virtual_table(quotes, height: 480) }
