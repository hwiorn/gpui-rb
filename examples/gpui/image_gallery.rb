# frozen_string_literal: true

require "gpui"

photos = Dir[File.join(File.dirname(__FILE__), "media", "ridge-*.png")].sort
page_number = GPUI.state(0)
manual = GPUI::GalleryCache.new(capacity: 30)
automatic = GPUI::GalleryCache.new(capacity: 30)
thumb = GPUI.style(width: 104, height: 65, radius: 4)

commands = GPUI::Commands.new
commands.register(:quit, shortcut: "cmd-q") { GPUI.desktop.close }
commands.menu("File") { |menu| menu.item("Quit", :quit) }
GPUI.run(commands: commands, title: "Ridge gallery", size: [830, 820]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 16)) do |page|
    page.row(gap: 16, style: GPUI.style(align: :center)) do |bar|
      bar.text("Shown: #{(page_number.value + 1) * 30}", size: 20, weight: :bold)
      bar.button("Next photos") do
        manual.clear
        page_number.value += 1
      end
    end
    [manual, automatic].each do |cache|
      label = cache == manual ? "Clear on next page" : "Keep 30 most recent"
      batch = Array.new(30) { |i| cache.fetch(photos.fetch((page_number.value * 6 + i) % photos.size)) }
      page.text("#{label}   /   #{cache.hits} hits   ·   #{cache.misses} reads", weight: :bold)
      scope = cache == manual ? :page : :collection
      page.image_cache(scope, generation: cache == manual ? page_number.value : 0) do |images|
        images.scroll(height: 305) do |list|
          list.grid(columns: 6, gap: 8) do |grid|
            batch.each { |photo| grid.gallery_image(photo, style: thumb) }
          end
        end
      end
    end
    page.text("Descriptor hits above · Native retention: page vs collection", size: 12)
  end
end
