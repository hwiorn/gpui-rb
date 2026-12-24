# frozen_string_literal: true

require "gpui"

calendar = GPUI::Calendar.new("2028-02-28", min: "2028-02-01", max: "2028-04-30")
slot = GPUI.state("10:00")
confirmed = GPUI.state("")
accent = GPUI.style(background: "#265fa8", hover: "#265fa8", color: "#ffffff", padding: 12)

GPUI.run(title: "Booking · Studio visit", size: [440, 580]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    page.text("Book a studio visit", size: 24, weight: :bold)
    page.text("30 minutes · Local time · February to April 2028")
    page.date_picker(calendar) { |_date| confirmed.value = "" }
    page.choice("Start time", slot, items: ["10:00", "14:00", "16:30"])
    appointment = "#{calendar.value} at #{slot.value}"
    booked = confirmed.value == appointment
    page.text(booked ? "Confirmed: #{appointment}" : "Selected: #{appointment}", weight: :bold)
    page.button("Confirm booking", style: accent, disabled: booked) { confirmed.value = appointment }
    page.text("This sample keeps your booking in this window only.")
  end
end
