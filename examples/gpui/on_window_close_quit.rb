# frozen_string_literal: true

require "gpui"

GPUI.windows do |app|
  2.times do |i|
    commands = GPUI::Commands.new.register(:close_window, shortcut: "cmd-w") { GPUI.desktop.close }
    features = GPUI::WindowFeatures.new(anchor: :center, offset: [i.zero? ? -245 : 245, 0])
    app.window(title: "Window #{i + 1}", size: [460, 340], commands: commands, features: features,
               theme: GPUI::Theme.new(background: "#505050", color: "#ffffff")) do |ui|
      ui.center(gap: 14) do |panel|
        panel.text("Window #{i + 1}", size: 24, weight: :bold)
        panel.text("Closing the last window ends the app.")
        panel.button("Close this window · Cmd-W") { commands.dispatch(:close_window) }
      end
    end
  end
end
