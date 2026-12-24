# frozen_string_literal: true

require "gpui"

mode = ENV.fetch("GPUI_WINDOW_KIND", "normal")
features = case mode
           when "popup" then GPUI::WindowFeatures.new(kind: :popup)
           when "floating" then GPUI::WindowFeatures.new(kind: :floating)
           when "dialog" then GPUI::WindowFeatures.new(kind: :dialog)
           when "custom" then GPUI::WindowFeatures.new(titlebar: :transparent)
           when "locked" then GPUI::WindowFeatures.new(movable: false, minimizable: false)
           when "normal" then GPUI::WindowFeatures.new
           else raise ArgumentError, "unknown GPUI_WINDOW_KIND"
           end
width = GPUI.state(800)
height = GPUI.state(600)
can_hide = GPUI::WindowFeatures.temporary_hide?
result = GPUI.state("Ready")
commands = GPUI::Commands.new.register(:close, shortcut: "cmd-q") { GPUI.desktop.close }
GPUI.windows do |app|
  # @type var open_child: ^(String, GPUI::WindowFeatures, ?resizable: bool, ?custom: bool, ?depth: Integer) -> void
  open_child = lambda do |title, options, resizable: true, custom: false, depth: 0|
    # @type var dimensions: [Integer, Integer]
    dimensions = depth > 1 ? [250, 200] : [300, 300]
    app.window(title: title, size: dimensions, features: options, resizable: resizable) do |child|
      if custom
        bar = GPUI.style(background: "#265fa8", height: 32, align: :center, justify: :center)
        child.row(style: bar) { |row| row.text("Custom Titlebar", style: GPUI.style(color: "#ffffff")) }
      end
      child.center(gap: 12) do |content|
        content.text("#{title} window", size: 18)
        if depth.positive?
          content.button("Open Nested Dialog") do
            open_child.call("Nested dialog", options, depth: depth + 1)
          end
          content.row(gap: 6) do |buttons|
            buttons.button("Confirm") do
              result.value = "#{title} confirmed"
              GPUI.desktop.close
            end
            buttons.button("Cancel") { GPUI.desktop.close }
          end
        else
          content.button("Close") { GPUI.desktop.close }
        end
      end
    end
  end

  # @type var prompt: ^(Array[String]) -> void
  prompt = lambda do |labels|
    GPUI.desktop.prompt("Are you sure?", buttons: labels) do |choice|
      result.value = choice == 0 ? "Confirmed" : "Cancelled"
    end
  end

  app.window(title: "Window controls", commands: commands, features: features, size: [800, 600],
             resizable: mode != "locked", on_resize: ->(w, h) { width.value = w; height.value = h }) do |ui|
    wrap = GPUI.style(wrap: true)
    ui.column(gap: 12, style: GPUI.style(padding: 20)) do |panel|
      panel.text("Window controls · #{mode}", size: 22, weight: :bold)
      panel.text("#{width.value} × #{height.value}")
      panel.row(gap: 6, style: wrap) do |actions|
        actions.button("Resize", disabled: mode == "locked") { GPUI.desktop.resize(height.value, width.value) }
        actions.button("Maximize") { GPUI.desktop.maximize }
        actions.button("Minimize", disabled: mode == "locked") { GPUI.desktop.minimize }
        actions.button("Fullscreen") { GPUI.desktop.toggle_fullscreen }
        actions.button("Hide Application", disabled: !can_hide) { GPUI.desktop.hide_application }
        actions.button("Close") { commands.dispatch(:close) }
      end
      panel.text("Child windows", weight: :bold)
      panel.row(gap: 6, style: wrap) do |actions|
        actions.button("Open normal") { open_child.call("Normal", GPUI::WindowFeatures.new) }
        actions.button("Open popup") { open_child.call("Popup", GPUI::WindowFeatures.new(kind: :popup)) }
        actions.button("Open floating") { open_child.call("Floating", GPUI::WindowFeatures.new(kind: :floating)) }
        actions.button("Open dialog") { open_child.call("Dialog", GPUI::WindowFeatures.new(kind: :dialog), depth: 1) }
        actions.button("Custom Titlebar") do
          open_child.call("Custom", GPUI::WindowFeatures.new(titlebar: :hidden), custom: true)
        end
      end
      panel.row(gap: 6, style: wrap) do |actions|
        actions.button("Invisible", disabled: !can_hide) do
          open_child.call("Initially invisible", GPUI::WindowFeatures.new(show: false))
        end
        actions.button("Unmovable") do
          open_child.call("Unmovable", GPUI::WindowFeatures.new(titlebar: :hidden, movable: false))
        end
        actions.button("Unresizable") { open_child.call("Unresizable", GPUI::WindowFeatures.new, resizable: false) }
        actions.button("Unminimizable") do
          open_child.call("Unminimizable", GPUI::WindowFeatures.new(minimizable: false))
        end
      end
      panel.text(can_hide ? "Hidden windows and apps return after three seconds." :
                            "Invisible windows and application hiding require macOS.", size: 12)
      panel.row(gap: 6, style: wrap) do |actions|
        actions.button("Prompt") { prompt.call(["OK", "Cancel"]) }
        actions.button("Custom Prompt") { prompt.call(["Proceed", "Go back"]) }
      end
      panel.text(result.value)
      panel.text("GPUI_WINDOW_KIND: normal, popup, floating, dialog, custom or locked", size: 12)
    end
  end
end
