# frozen_string_literal: true

require "gpui"

# Eight 32-pixel bars in full-range NV12. Each chroma pair describes a 2-by-2 luma block.
y_values = [255, 226, 179, 150, 105, 76, 29, 0]
chroma = [[128, 128], [1, 149], [171, 1], [44, 21], [212, 235], [85, 255], [255, 107], [128, 128]]
luma = y_values.map { |y| [y].pack("C") * 32 }.join * 128
color = GPUI::PixelBuffer.from_planes(width: 256, height: 128, luma: luma,
                                      chroma: chroma.map { |pair| pair.pack("CC") * 16 }.join * 64)
monochrome = GPUI::PixelBuffer.from_planes(width: 256, height: 128, luma: luma,
                                           chroma: [128].pack("C") * (256 * 64))
muted = GPUI.state(false)

GPUI.app(title: "Color bars", size: [340, 270]) do |ui|
  ui.text("Full-range NV12", size: 18, weight: :bold)
  ui.surface(muted.value ? monochrome : color)
  ui.text(muted.value ? "Luma only" : "Luma and chroma")
  ui.button(muted.value ? "Restore color" : "Mute color") { muted.value = !muted.value }
end
