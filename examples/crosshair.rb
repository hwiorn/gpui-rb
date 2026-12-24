require "gpui"

x = GPUI.state(0.0)
GPUI.run(title: "Crosshair") do |ui|
  ui.interactive(on_move: ->(event) { x.value = event.x }, style: GPUI.style(width: 320, height: 160)) do |area|
    area.canvas(width: 320, height: 160) do |canvas|
      canvas.line(x.value, 0, x.value, 160, color: "#265fa8")
    end
  end
end
