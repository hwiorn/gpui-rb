# frozen_string_literal: true

require "gpui"

GPUI.windows do |app|
  4.times do |i|
    movable = i.even?
    custom = i >= 2
    title = "#{custom ? 'Transparent' : 'Standard'} · #{movable ? 'Movable' : 'Locked'}"
    features = GPUI::WindowFeatures.new(anchor: :center, offset: [movable ? -210 : 210, custom ? 126 : -126],
                                        titlebar: custom ? :transparent : :standard, movable: movable)
    app.window(title: title, size: [400, 228], features: features) do |ui|
      ui.center(gap: 10) do |panel|
        panel.text(title, size: 19, weight: :bold)
        panel.text("Try dragging the title bar.")
        panel.text("Your window manager may override this request.", size: 12)
        panel.button("Close") { GPUI.desktop.close }
      end
    end
  end
end
