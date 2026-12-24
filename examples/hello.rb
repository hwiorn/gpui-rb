require "gpui"

GPUI.app(size: [320, 120]) { |ui| ui.center { |box| box.text("Hello, Ruby!") } }
