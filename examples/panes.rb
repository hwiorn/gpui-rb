# frozen_string_literal: true

require "gpui"

width = GPUI.state(180)
GPUI.run(title: "Panes") do |ui|
  ui.split(width, width: 620, height: 220, min_pane: 110) do |split|
    split.column { |bar| bar.text("Sidebar: #{width.value} px") }
    split.scroll(axis: :horizontal, height: 180, gap: 12) do |list|
      30.times { |i| list.text("Document #{i}", style: GPUI.style(min_width: 120)) }
    end
  end
end
