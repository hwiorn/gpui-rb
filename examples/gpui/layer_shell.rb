# frozen_string_literal: true

require "gpui"

wayland = GPUI::WindowFeatures.layer_shell?
features = if wayland
             GPUI::WindowFeatures.new(kind: :layer_shell, titlebar: :hidden, background: :transparent, focus: false)
           else
             GPUI::WindowFeatures.new
           end
time = GPUI.state(Time.now)
local = GPUI.state(false)
start = -> { GPUI.tasks.every(0.5) { time.value = Time.now } }

GPUI.run(title: "Layer clock", size: [500, 200], theme: :dark, features: features, on_open: start,
         app_id: "org.gpuirb.clock", app_name: "Layer Clock") do |ui|
  ui.center(gap: 10) do |clock|
    clock.text(wayland ? "Wayland layer requested" : "Standard window · Wayland layer unavailable")
    clock.text((local.value ? time.value : time.value.getutc).strftime("%H:%M:%S"), size: 52, weight: :bold)
    clock.row(gap: 8) do |controls|
      controls.text(local.value ? "Local" : "UTC")
      controls.button(local.value ? "UTC" : "Local time") { local.value = !local.value }
      controls.button("Close") { GPUI.desktop.close }
    end
  end
end
