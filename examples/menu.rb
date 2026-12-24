require "gpui"

status = GPUI.state("Ready")
commands = GPUI::Commands.new
commands.register(:reset, shortcut: "cmd-r") { status.value = "Reset" }
commands.register(:clear, shortcut: "cmd-k") { status.value = "" }
commands.menu("Example") do |menu|
  menu.item("Reset", :reset)
  menu.separator
  menu.submenu("Advanced") { |sub| sub.item("Clear", :clear, disabled: true) }
end

GPUI.run(commands: commands) { |ui| ui.text(status.value) }
