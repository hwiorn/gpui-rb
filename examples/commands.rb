require "gpui"

count = GPUI.state(0)
commands = GPUI::Commands.new
commands.register(:increment, shortcut: "cmd-i") { count.value += 1 }
GPUI.run(commands:) do |ui|
  ui.text("Count: #{count.value}")
  ui.button("Increment (Cmd-I)") { commands.dispatch(:increment) }
end
