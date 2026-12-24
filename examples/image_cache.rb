# frozen_string_literal: true

require "gpui"

photos = Dir[File.join(File.dirname(__FILE__), "gpui", "media", "ridge-*.png")].sort.first(6)
generation = GPUI.state(0)
index = GPUI.state(0)

GPUI.run(title: "Image cache", size: [536, 444]) do |ui|
  ui.center(gap: 16) do |page|
    page.text("Native cache   /   Generation #{generation.value}", size: 18, weight: :bold)
    page.image_cache(:album, generation: generation.value) do |cache|
      cache.image(photos.fetch(index.value), style: GPUI.style(width: 384, height: 240))
    end
    page.text("Photo #{index.value + 1} of #{photos.size}")
    page.row(gap: 8) do |bar|
      bar.button("Previous") { index.value = (index.value - 1) % photos.size }
      bar.button("Next") { index.value = (index.value + 1) % photos.size }
      bar.button("Reset cache") { generation.value += 1 }
    end
  end
end
