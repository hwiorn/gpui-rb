# frozen_string_literal: true

require "gpui"

art = File.join(File.dirname(__FILE__), "gpui", "media", "ridge-01.png")
preview = GPUI.state(true)
registry = GPUI::ImageRegistry.new.register("png") { |path| preview.value ? File.binread(path) : nil }
preview_style = GPUI::ImageStyle.new(fit: :fill, loading: "Loading preview")
# Each CbCr pair colors a 2-by-2 block of luma samples in this NV12 surface.
luma = [226, 226, 150, 150, 76, 76, 29, 29].pack("C*") * 2
color_bars = luma + [1, 149, 44, 21, 85, 255, 255, 107].pack("C*")
gray_bars = luma + [128].pack("C") * 8
mono = GPUI.state(false)
zoom = GPUI.state(false)
mark = '<svg viewBox="0 0 48 48"><path fill="#225588" d="M6 41 L24 6 L42 41 Z"/></svg>'
artwork = { "mark" => GPUI::ImageAsset.new(mark) }
icons = GPUI::ImageProvider.new { |name| artwork.fetch(name.to_s) }
GPUI.run(title: "Image treatments", size: [620, 400]) do |ui|
  # @type var fit: :cover | :contain
  fit = zoom.value ? :cover : :contain
  ui.center(gap: 16) do |page|
    page.image_cache(:photos, capacity: 8) do |cache|
      cache.row(gap: 10) do |photos|
        photos.img(art, fit: fit, grayscale: mono.value,
                   loading: "Decoding", fallback: "Preview unavailable", style: GPUI.style(width: 250, height: 180))
        missing = photos.image_content(gap: 4, style: GPUI.style(padding: 8)) do |message|
          message.text("No preview", weight: :bold)
          message.row(gap: 4) do |actions|
            actions.button("Load preview") { preview.value = true }
          end
        end
        photos.image(art, registry: registry, image_style: preview_style, fallback: missing, style: GPUI.style(width: 180, height: 180))
      end
    end
    page.row(gap: 12, style: GPUI.style(align: :center)) do |preview_row|
      preview_row.text("NV12 surface", weight: :bold)
      preview_row.surface(width: 8, height: 2, nv12: mono.value ? gray_bars : color_bars, fit: fit, size: [308, 48])
    end
    page.row(gap: 12) do |bar|
      bar.svg(:mark, assets: icons, tint: "#265FA8", rotation: 30, scale: [0.8, 0.8], translate: [1, 0], alpha: 0.6, duration_ms: 950,
              from: { rotation: -30, alpha: 1.0 }, easing: :ease_in_out, alpha_easing: ->(t) { t * t }, max_fps: 30)
      bar.svg_data(mark, tint: "#265FA8", duration_ms: 1600, spin: true, max_fps: 30)
      bar.button("Hide preview", disabled: !preview.value) { preview.value = false }
      bar.button(mono.value ? "Color" : "Grayscale") { mono.value = !mono.value }
      bar.button(zoom.value ? "Contain" : "Cover") { zoom.value = !zoom.value }
    end
  end
end
