require "gpui"

count = GPUI.state(0)
GPUI.run(title: "Keyboard controls") do |ui|
  ui.text("Total: #{count.value}")
  ui.row(gap: 6) do |row|
    row.button("Add", tooltip: "Increase total") { count.value += 1 }
    row.button("Clear", disabled: count.value.zero?, tooltip: "Reset total") { count.value = 0 }
  end
end
