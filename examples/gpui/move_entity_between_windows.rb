# frozen_string_literal: true

require "gpui"

host = GPUI.state("A")
ticks = GPUI.state(0)
moves = GPUI.state(0)
last = GPUI.state("None")
tick = lambda do
  last.value = host.value
  ticks.value += 1
end

# Both hosts are declared at launch. Only the active host advances the shared clock.
GPUI.windows do |app|
  %w[A B].each do |name|
    other = name == "A" ? "B" : "A"
    clock = -> { GPUI.tasks.every(1) { tick.call if host.value == name } }
    app.window(title: "Host #{name}", size: [360, 320], on_open: clock) do |ui|
      ui.column(gap: 12, style: GPUI.style(padding: 16, align: :center)) do |page|
        page.text("Window #{name}", size: 22, weight: :bold)
        page.text("Keep both windows open for this demo.")
        if host.value == name
          page.text("Ticks: #{ticks.value}")
          page.text("Last tick: #{last.value}")
          page.text("Moves: #{moves.value}")
          page.row(gap: 8) do |controls|
            controls.button("Tick", &tick)
            controls.button("Move to #{other}") do
              next unless host.value == name

              moves.value += 1
              host.value = other
            end
          end
        else
          page.text("The counter is in window #{other}.")
          page.button("Bring counter here") do
            next if host.value == name

            moves.value += 1
            host.value = name
          end
        end
      end
    end
  end
end
