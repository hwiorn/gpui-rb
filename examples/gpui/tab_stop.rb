# frozen_string_literal: true

require "gpui"

message = GPUI.state("Press Tab or Shift-Tab, then Enter to activate.")
plain = GPUI.style(background: "#ffffff", hover: "#f1f3f4", border: "#b8bec6", padding: 12, text_align: :center)
dark = GPUI.style(background: "#202124", hover: "#45475a", color: "#ffffff", grow: 1, padding: 12, text_align: :center)
blue = "#265fa8"

GPUI.run(title: "Tab stops", size: [720, 640]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 24)) do |page|
    page.text("Tab stops and order", size: 22, weight: :bold)
    page.text(message.value)
    [1, 2, 3, 0, 2].each_with_index do |index, position|
      label = index.zero? ? "Not a tab stop" : "Item #{position + 1}  /  Tab index #{index}"
      style = index.zero? ? plain.with(opacity: 0.5) : plain
      page.button(label, tab_index: index, tab_stop: !index.zero?, focus: blue, style: style) do
        message.value = "Activated: #{label}"
      end
    end
    page.row(gap: 12) do |row|
      [1, 2].each do |number|
        label = "Button #{number}"
        row.button(label, tab_index: 3 + number, style: dark, focus: blue) { message.value = "Activated: #{label}" }
      end
    end
    [6, 7].each do |group|
      page.tab_group(group, gap: 12) do |row|
        [1, 2, 3].each do |index|
          label = "Tab index [#{group}, #{index}]"
          row.button(label, tab_index: index, style: dark, focus: blue) { message.value = "Activated: #{label}" }
        end
      end
    end
  end
end
