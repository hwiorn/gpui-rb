# frozen_string_literal: true

require "gpui"

progress = GPUI.state(0)
GPUI.run(title: "Motion") do |ui|
  ui.text("Progress: #{progress.value}%")
  ui.button("Animate") do
    GPUI.tasks.animate(progress, to: 100, duration: 1.0, easing: :ease_in_out)
  end
  ui.button("Reverse") do
    GPUI.tasks.animate(progress, to: 0, duration: 1.0, easing: :ease_out)
  end
end
