require "gpui"

selection = GPUI.state("Overview")
toolbar = GPUI.style(align: :center, justify: :between, wrap: true, padding: 6)
label = GPUI.style(grow: 1, min_width: 120, font: "Helvetica Neue")

GPUI.run(title: "Responsive toolbar", size: [480, 240]) do |ui|
  ui.row(gap: 6, style: toolbar) do |row|
    row.text(selection.value, style: label)
    row.button("Overview") { selection.value = "Overview" }
    row.button("Details") { selection.value = "Details" }
  end
end
