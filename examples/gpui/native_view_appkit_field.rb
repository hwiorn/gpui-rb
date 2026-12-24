# frozen_string_literal: true

require "gpui"

field = GPUI.state("")
submitted = GPUI.state("")
fallback = GPUI.state("Editable GPUI text")
GPUI.run(title: "Keyboard input", size: [580, 570]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 18)) do |stack|
    stack.text("Move keyboard input between fields", weight: :bold, size: 20)
    stack.native_view(:web, "Local page. Click a field below and type.", width: 440, height: 120)
    if GPUI::WindowFeatures.native_views?
      stack.text("AppKit editor · edits remain inside the native view")
      stack.native_view(:text, "An AppKit field", width: 440, height: 110)
    else
      stack.text("AppKit unavailable · GPUI fallback")
      stack.input(fallback, multiline: true, placeholder: "Fallback editor")
    end
    stack.input(field, placeholder: "GPUI field")
    stack.button("Apply") { submitted.value = field.value }
    stack.text("Submitted: #{submitted.value}")
  end
end
