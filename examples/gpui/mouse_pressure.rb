# frozen_string_literal: true

require "gpui"

amount = GPUI.state(0.0)
stage = GPUI.state(0)
source = GPUI.state("Press the pad with a pressure-sensitive trackpad.")
simulation = GPUI.state(0)
# @type var sense: GPUI::pressure_handler
sense = lambda do |event|
  amount.value = event.pressure
  stage.value = event.stage
  source.value = "Trackpad input"
end
# @type var simulate: ^(Integer) -> void
simulate = lambda do |percent|
  amount.value = percent / 100.0
  stage.value = percent.zero? ? 0 : (percent < 75 ? 1 : 2)
  source.value = "Simulated input"
end
pad = GPUI.style(width: 400, height: 176, align: :center, justify: :center,
                 background: "#505050", border: "#0000ff", border_width: 1)
ink = GPUI.style(color: "#ffffff")

GPUI.run(title: "Mouse pressure", size: [460, 390]) do |ui|
  ui.column(gap: 12, style: GPUI.style(align: :center, padding: 12)) do |page|
    page.interactive(on_pressure: sense, style: pad) do |area|
      area.text("Pressure stage: #{stage.value}", size: 20, style: ink)
      area.text(format("Pressure amount: %.2f", amount.value), size: 20, style: ink)
    end
    page.text(source.value)
    page.slider("Simulate pressure (%)", simulation, min: 0, max: 100, width: 300, &simulate)
    page.button("Try firm press") do
      simulation.value = 90
      simulate.call(90)
    end
  end
end
