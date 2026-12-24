# frozen_string_literal: true

require "gpui"

palette = GPUI.state(false)
shown = GPUI.state(true)
page = GPUI.state(1)
dark = GPUI.state(false)
clicks = GPUI.state(0)
query = GPUI.state("")
notes = GPUI.state("")
split = GPUI.state(275)
commands = GPUI::Commands.new.register(:palette, shortcut: "cmd-shift-p") { palette.value = !palette.value }

GPUI.run(title: "Native view", size: [920, 580], commands: commands) do |ui|
  ui.split(split, width: 900, height: 550, min_pane: 240) do |panes|
    panes.column(gap: 12, style: GPUI.style(padding: 14)) do |side|
      side.text("GPUI content", size: 20, weight: :bold)
      side.input(notes, placeholder: "Type here")
      side.button(shown.value ? "Hide page" : "Show page") { shown.value = !shown.value }
      side.button("Next page") { page.value = page.value == 1 ? 2 : 1; shown.value = true }
      side.button("Palette · Cmd-Shift-P") { commands.dispatch(:palette) }
      if palette.value
        side.input(query, placeholder: "Palette text")
        side.text("Typed: #{query.value}")
        side.button("Count") { clicks.value += 1 }
        side.text("Clicks: #{clicks.value}")
      end
    end
    style = dark.value ? GPUI.style(background: "#30343a", color: "#ffffff") : GPUI.style(background: "#fdf6e3")
    panes.column(gap: 12, style: style.merge(GPUI.style(padding: 16))) do |content|
      if shown.value
        content.text("Page #{page.value}", size: 21, weight: :bold)
        content.text(GPUI::WindowFeatures.native_views? ? "Local WebKit document" : "Plain text fallback")
        body = page.value == 1 ? "Page one. Open the palette while reading this local page." : "Page two. Drag the divider to adjust the reading area."
        content.native_view(:web, body, width: 360, height: 220)
        content.button("Toggle page surround") { dark.value = !dark.value }
      else
        content.text("Page hidden")
      end
    end
  end
end
