# frozen_string_literal: true

require "gpui"

shadow = GPUI.state(true)
dimensions = GPUI.state("520 × 320")
features = GPUI::WindowFeatures.new(titlebar: :transparent, decorations: :client, movable: true)
GPUI.run(title: "Client decorations", size: [520, 320], features: features,
         on_resize: ->(w, h) { dimensions.value = "#{w} × #{h}" }) do |ui|
  ui.center do |frame|
    # Layered borders preview a shadow without changing the system compositor.
    frame.column(style: GPUI.style(background: shadow.value ? "#b8bec6" : "#ffffff", padding: 6, radius: 10)) do |edge|
      edge.column(style: GPUI.style(background: shadow.value ? "#687889" : "#ffffff", padding: 3, radius: 8)) do |inner|
        inner.column(gap: 14, style: GPUI.style(background: "#ffffff", padding: 18, radius: 6)) do |panel|
          panel.text("Client-side shadow preview", weight: :bold, size: 19)
          panel.text("Resize the window using the system frame.")
          panel.text(dimensions.value)
          panel.text(shadow.value ? "Shadow on" : "Shadow off")
          panel.row(gap: 8) do |controls|
            controls.button("Toggle shadow") { shadow.value = !shadow.value }
            controls.button("Maximize") { GPUI.desktop.maximize }
            controls.button("Close") { GPUI.desktop.close }
          end
        end
      end
    end
  end
end
