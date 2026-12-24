# frozen_string_literal: true

require "gpui"

count = GPUI.state(0)
enabled = GPUI.state(false)
accent = GPUI.style(background: "#89b4fa", color: "#1e1e2e", hover: "#b4befe", padding: 12)
dark = GPUI::Theme.new(background: "#1e1e2e", color: "#cdd6f4",
                       button: GPUI.style(background: "#585b70", hover: "#45475a", color: "#ffffff", padding: 12))

GPUI.run(title: "GPUI Accessibility Demo", size: [530, 420], theme: dark) do |ui|
  ui.column(gap: 16, style: GPUI.style(padding: 24)) do |page|
    page.text("Accessibility Demo", size: 24, weight: :bold)
    page.row(gap: 12) do |controls|
      spin = GPUI::Accessibility.spin_button(value: count.value, min: 0,
                                             on_increment: -> { count.value += 1 },
                                             on_decrement: -> { count.value = [0, count.value - 1].max })
      controls.button("Count: #{count.value}", style: accent, a11y: spin) { count.value += 1 }
      controls.button("Decrease") { count.value = [0, count.value - 1].max }
      controls.button("Reset") { count.value = 0 }
    end
    page.row(gap: 12, style: GPUI.style(align: :center)) do |toggle|
      toggle.button("Enable feature", style: enabled.value ? accent : GPUI.style, a11y: GPUI::Accessibility.switch(enabled.value)) { enabled.value = !enabled.value }
      toggle.text(enabled.value ? "On" : "Off", weight: :bold)
    end
    page.text("Tasks", weight: :bold)
    ["Write code", "Run tests", "Ship it"].each_with_index { |task, i| page.text("#{i + 1}. #{task}") }
    page.text("The task list uses plain text, not list-item roles.", size: 12)
  end
end
