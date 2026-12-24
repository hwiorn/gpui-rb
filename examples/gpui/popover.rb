# frozen_string_literal: true

require "gpui"

depth = GPUI.state(0)
trigger = GPUI.style(background: "#202124", hover: "#45475a", color: "#ffffff", padding: 12)
panel = GPUI.style(background: "#ffffff", border: "#b8bec6", padding: 12, width: 256, radius: 4)
child_panel = GPUI.style(background: "#ffffff", border: "#265fa8", padding: 12, width: 216, radius: 4)

GPUI.run(title: "Nested popovers", size: [800, 540]) do |ui|
  ui.center(gap: 12) do |page|
    page.row(gap: 24) do |row|
      row.column do |base|
        base.text("Always open", style: trigger)
        base.deferred(priority: 0) do |layer|
          layer.anchored(x: -12, y: 6, position_mode: :local, fit: :snap, margin: 8) do |popover|
            popover.column(style: panel, gap: 6) do |body|
              body.text("Default popover", weight: :bold)
              body.text("This layer stays above the bars.")
            end
          end
        end
      end
      row.column do |control|
        control.button("Open popover", style: trigger) { depth.value = 1 }
        if depth.value.positive?
          control.deferred(priority: 1) do |layer|
            layer.anchored(x: 0, y: 6, position_mode: :local, fit: :snap, margin: 8,
                           on_mouse_down_out: depth.value == 2 ? nil : -> { depth.value = 0 }) do |popover|
              popover.column(style: panel, gap: 12) do |body|
                body.text("First level", weight: :bold)
                body.text("Click outside to dismiss.")
                body.button("Close popover") { depth.value = 0 }
                body.button("Child popover", style: trigger) { depth.value = 2 }
                if depth.value == 2
                  body.deferred(priority: 2) do |top|
                    top.anchored(x: 48, y: -48, position_mode: :local, fit: :snap, margin: 8,
                                 on_mouse_down_out: -> { depth.value = 1 }) do |child|
                      child.column(style: child_panel, gap: 12) do |content|
                        content.text("Second level", weight: :bold)
                        content.text("Nested above the first layer.")
                        content.button("Close child") { depth.value = 1 }
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
    page.text("Both popovers float above this text and the color bars.")
    ["#ffbebe", "#ffffbf", "#bfbfff", "#bfffbf"].each do |color|
      page.column(style: GPUI.style(width: 480, height: 8, background: color)) {}
    end
  end
end
