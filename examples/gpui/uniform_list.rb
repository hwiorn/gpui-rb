# frozen_string_literal: true

require "gpui"

feedback = GPUI.state("Choose an item")
GPUI.run(title: "Uniform list", size: [300, 300]) do |ui|
  ui.text(feedback.value, weight: :bold)
  ui.uniform_list(count: 50, height: 260, row_height: 28) do |row, index|
    label = "Item #{index + 1}"
    row.button(label, style: GPUI.style(height: 28, padding_y: 2, background: "#FFFFFF", text_align: :left)) do
      feedback.value = "Clicked #{label}"
    end
  end
end
