# frozen_string_literal: true

require "gpui"

paper = GPUI.state("A4")
copies = GPUI.state(1)
GPUI.run(title: "Print settings") do |ui|
  ui.column(gap: 12) do |form|
    form.choice("Paper", paper, items: ["A4", "Letter", "Legal"])
    form.stepper("Copies", copies, min: 1, max: 20)
    form.progress("Capacity used", copies.value / 20.0)
  end
end
