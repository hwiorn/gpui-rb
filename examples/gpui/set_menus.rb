# frozen_string_literal: true

require "gpui"

grid = GPUI.state(false)
commands = GPUI::Commands.new
commands.register(:toggle, shortcut: "cmd-t") { grid.value = !grid.value }
commands.register(:list, shortcut: "cmd-l") { grid.value = false }
commands.register(:grid, shortcut: "cmd-g") { grid.value = true }
commands.register(:unavailable, shortcut: "cmd-u") { grid.value = true }
commands.register(:quit, shortcut: "cmd-q") { GPUI.desktop.close }
commands.menu("View") do |menu|
  menu.item("Disabled item", :unavailable, disabled: true)
  menu.separator
  menu.item("Toggle mode", :toggle)
  menu.submenu("Mode") do |modes|
    modes.item("List", :list)
    modes.item("Grid", :grid)
  end
  menu.separator
  menu.item("Quit", :quit)
end

tile = GPUI.style(padding: 10, background: "#f1f3f4", radius: 4)
GPUI.run(title: "View menu", commands: commands, size: [470, 340]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    page.text(grid.value ? "Grid mode" : "List mode", size: 22)
    page.text("Use View > Mode where native menus are available.")
    page.button("Toggle mode") { commands.dispatch(:toggle) }
    page.grid(columns: grid.value ? 2 : 1, gap: 6) do |items|
      %w[Documents Pictures Music Downloads].each { |name| items.text(name, style: tile) }
    end
  end
end
