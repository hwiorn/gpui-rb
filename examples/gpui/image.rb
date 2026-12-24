# frozen_string_literal: true

require "gpui"

art = File.join(File.dirname(__FILE__), "media")
frames = Dir[File.join(art, "ridge-*.png")].sort
index = GPUI.state(0)
commands = GPUI::Commands.new
commands.register(:quit, shortcut: "cmd-q") { GPUI.desktop.close }
commands.menu("File") { |menu| menu.item("Quit", :quit) }
GPUI.run(commands: commands, title: "Image sources", size: [830, 640]) do |ui|
  path = frames.fetch(index.value)
  ui.scroll(height: 600, gap: 16) do |list|
    list.center(gap: 16) do |page|
      page.button("Next image") { index.value = (index.value + 1) % frames.length }
      page.row(gap: 24) do |row|
        row.column(gap: 8) do |file|
          file.text("JPEG · EXIF rotation")
          file.image(File.join(art, "south.jpg"), style: GPUI.style(width: 192, height: 120))
        end
        row.column(gap: 8) do |fixture|
          fixture.text("Local PNG fixture")
          fixture.image(path, style: GPUI.style(width: 192, height: 120))
        end
        row.column(gap: 8) do |asset|
          asset.text("SVG asset")
          asset.svg(File.join(art, "sail-2.svg"), style: GPUI.style(width: 120, height: 120))
        end
      end
      page.row(gap: 24) do |row|
        row.column(gap: 8) do |item|
          item.text("Auto width")
          item.image(path, style: GPUI.style(height: 112))
        end
        row.column(gap: 8) do |item|
          item.text("Auto height")
          item.image(path, style: GPUI.style(width: 180))
        end
      end
      page.text("Constrained width")
      page.image(path, style: GPUI.style(max_width: 148))
    end
  end
end
