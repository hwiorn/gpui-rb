# frozen_string_literal: true

require "gpui"

revision = GPUI.state(0)
pending = GPUI.state(false)
status = GPUI.state("No notification requested")
tag = "example"
actions = { "open" => "Open", "snooze" => "Snooze" }

GPUI.run(title: "System notifications", size: [550, 300], theme: :dark,
         app_id: "org.example.gpui.notifications", app_name: "GPUI Notifications") do |ui|
  ui.column(gap: 14, style: GPUI.style(padding: 18)) do |page|
    page.text("System notifications", size: 24, weight: :bold)
    page.text("Posting again replaces the previous notification.")
    page.row(gap: 10) do |bar|
      bar.button("Show or replace") do
        revision.value += 1
        number = revision.value
        GPUI.desktop.system_notification("Example notification #{number}", tag: tag,
                                         body: "Click this message or choose an action.", actions: actions) do |action|
          pending.value = false
          status.value = "Response #{number}: #{action || 'body'}"
        end
        pending.value = true
        status.value = "Requested notification #{number}"
      end
      bar.button("Dismiss", disabled: !pending.value) do
        GPUI.desktop.dismiss_notification(tag)
        pending.value = false
        status.value = "Dismissed notification #{revision.value}"
      end
    end
    page.text(status.value, weight: :bold)
    page.text("Delivery depends on system permissions and platform support.")
    page.text("On macOS, use an app bundle for delivery.")
  end
end
