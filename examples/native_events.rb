# frozen_string_literal: true

require "gpui"

confirm = GPUI::ScopeAction.new(:confirm, payload: {"source" => "Enter"})
clear_hint = GPUI.tooltip(description: "Clear recorded events", gap: 6, style: GPUI.style(padding: 6)) do |tip|
  tip.row(gap: 6) do |row|
    row.svg_data('<svg width="16" height="16"><path d="M3 3L13 13M3 13L13 3" stroke="white"/></svg>',
                 style: GPUI.style(width: 16, height: 16))
    row.rich_text do |line|
      line.span("Clear ", weight: :bold)
      line.span("recorded events")
    end
  end
end
stop = GPUI.state(false)
# @type var initial: Array[String]
initial = []
history = GPUI.state(initial)
# @type var record: ^(String, GPUI::RoutedEvent) -> void
record = lambda do |scope, event|
  detail = event.action || event.key || event.stage || event.button
  detail = "Confirm via #{event.payload["source"]}" if event.action == :confirm
  entry = "#{scope} · #{event.phase} · #{event.kind} #{detail}".strip
  history.value = [*history.value, entry].last(9)
end

GPUI.run(title: "Event routing", size: [580, 540]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    page.text("Capture and bubble", weight: :bold, size: 20)
    page.text("Click the pad or focus it and press Enter to dispatch an action.")
    page.row do |bar|
      bar.button(stop.value ? "Allow bubbling" : "Stop at pad") { stop.value = !stop.value }
      bar.button("Clear log", tooltip: clear_hint) { history.value = [] }
    end
    page.event_scope(key: :frame, capture: [:press, :action, :pinch], bubble: [:press, :action, :pinch],
                     on_event: ->(e) { record.call("Frame", e) },
                     style: GPUI.style(border: "#b8bec6", padding: 12)) do |frame|
      frame.event_scope(key: :pad, focusable: true, key_context: "Pad", bindings: {"enter" => confirm},
                        debug_selector: "pad", capture: [:press, :action],
                        bubble: [:press, :action, :pinch, :back, :pressure, :modifiers, :exit],
                        on_event: ->(e) {
                          record.call("Pad", e)
                          e.stop_propagation if stop.value && e.phase == :bubble && e.action != :next_control && e.action != :previous_control
                        }, style: GPUI.style(padding: 18, background: "#f1f3f4")) do |pad|
        pad.button("Confirm here") do
          GPUI.desktop.dispatch_action(GPUI::ScopeAction.new(:confirm, payload: {"source" => "button"}))
        end
        pad.text(stop.value ? "Pad · stops bubbling" : "Pad · bubbles to frame", weight: :bold)
      end
    end
    history.value.each { |entry| page.text(entry) }
  end
end
