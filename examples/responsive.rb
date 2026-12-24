# frozen_string_literal: true

require "gpui"

width = GPUI.state(760)
GPUI.run(title: "Responsive", size: [760, 420],
         on_resize: ->(w, _h) { width.value = w }) do |ui|
  ui.row(gap: 12) do |row|
    row.text("Folders", weight: :bold) if width.value >= 600
    row.text("Workspace · #{width.value}px")
  end
end
