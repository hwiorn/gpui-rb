# frozen_string_literal: true

require "gpui"

count = GPUI.state(0)
increment = -> { count.value += 1 }
decrement = -> { count.value -= 1 }
# @type var navigate: GPUI::key_handler
navigate = lambda do |event|
  case event.key
  when "up" then increment.call
  when "down" then decrement.call
  end
end
panel = GPUI.style(background: "#1e1e2e", grow: 1, align: :center, justify: :center)
button = GPUI.style(background: "#313244", hover: "#45475a", color: "#cdd6f4", padding_x: 16, padding_y: 8)
GPUI.run(title: "Testable counter", size: [330, 260], theme: :dark) do |ui|
  ui.column(gap: 12, style: panel) do |card|
    card.interactive(on_key_down: navigate, style: GPUI.style(padding: 6)) do |display|
      display.text(count.value.to_s, size: 32, style: GPUI.style(color: "#cdd6f4"))
    end
    card.row(gap: 8) do |bar|
      bar.button("−", style: button, &decrement)
      bar.button("+", style: button, &increment)
    end
    card.row(gap: 8) do |bar|
      bar.button("Load", style: button) { GPUI.tasks.after(0) { count.value = 100 } }
      bar.button("Reload", style: button) { GPUI.tasks.after(0) { count.value += 50 } }
    end
    card.text("Tab to the counter, then press Up or Down.", size: 12)
  end
end
