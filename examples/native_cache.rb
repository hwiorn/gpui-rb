# frozen_string_literal: true

require "gpui"

store = GPUI::ImageStore.new
art = File.join(File.dirname(__FILE__), "gpui", "media")
files = %w[ridge-00.png ridge-01.png ridge-02.png].map { |name| File.join(art, name) }
provider = GPUI::ImageProvider.new(store:, capacity: 3) { |name| File.join(art, name.to_s) }
preview = GPUI.state(false)

GPUI.run(title: "Image cache", size: [560, 340]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    page.row(gap: 6) do |bar|
      bar.button("Preload") { files.each { |path| provider.load(File.basename(path)) } }
      bar.button("Remove first") { preview.value = false; store.remove(files.first.to_s) }
      bar.button("Clear") { preview.value = false; store.clear }
      bar.button(preview.value ? "Hide" : "Show") { preview.value = !preview.value }
    end
    page.image_cache(provider) do |gallery|
      snapshot = store.snapshot
      if snapshot
        gallery.text("Native entries: #{snapshot.length}", weight: :bold)
        files.each do |path|
          entry = snapshot.entries[path]
          gallery.text("#{File.basename(path)}: #{entry ? entry.status : "not retained"}")
        end
      else
        gallery.text("Waiting for the native cache")
      end
      if preview.value
        gallery.div(display: :row, gap: 6, image_cache: provider) do |row|
          files.each do |path|
            image = store[path]&.pixels
            tile = GPUI.style(width: 140, height: 94)
            image ? row.cached_image(image, style: tile) : row.image(path, style: tile)
          end
        end
      end
    end
  end
end
