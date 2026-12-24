require "gpui"

count = GPUI.state(0)
button = GPUI.style(width: 72, text_align: :center)
GPUI.app(title: "Counter", size: [280, 160]) do |ui|
  ui.center(gap: 12) do |col|
    col.text("Count: #{count.value}", size: 22, weight: :bold)
    col.row(gap: 8) do |row|
      row.button("-", style: button) { count.value -= 1 }
      row.button("+", style: button) { count.value += 1 }
    end
  end
end
