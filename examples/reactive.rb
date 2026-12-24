require "gpui"

quantity = GPUI.state(1)
total = GPUI.computed { quantity.value * 100 }
GPUI.run(title: "Cart") do |ui|
  ui.column do |col|
    col.text("Total: #{total.value}")
    col.button("Add") { quantity.value += 1 }
  end
end
