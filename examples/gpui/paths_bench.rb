# frozen_string_literal: true
require "gpui"

star = GPUI::Path.new do |path|
  path.move_to(350, 100)
  path.line_to(370, 160)
  path.line_to(430, 160)
  path.line_to(380, 200)
  path.line_to(400, 260)
  path.line_to(350, 220)
  path.line_to(300, 260)
  path.line_to(320, 200)
  path.line_to(270, 160)
  path.line_to(330, 160)
  path.close
end

running = GPUI.state(true)
frames = GPUI.state(0)
start = -> { GPUI.tasks.every(1.0 / 60) { frames.value += 1 if running.value } }
GPUI.run(title: "Vulkan · Path workload", size: [1024, 768], on_open: start) do |ui|
  ui.row(gap: 12, style: GPUI.style(align: :center, padding: 8)) do |bar|
    bar.button(running.value ? "Pause" : "Resume") { running.value = !running.value }
    bar.text("2,000 overlapping paths · Frame #{frames.value}")
  end
  ui.canvas(width: 1024, height: 600) do |c|
    2000.times do
      c.gradient_path(star, from: "#facc15", to: "#d56d0c", angle: 180, start: 0.7, space: :oklab)
    end
  end
end
