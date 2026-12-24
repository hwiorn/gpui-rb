# frozen_string_literal: true

require "gpui"

view = GPUI::Viewport.new(500, 500)
GPUI.run(title: "Nested scrolling", size: view.size, on_resize: view.on_resize) do |ui|
  width, height = view.size
  ui.scroll(height: height, width: width, gap: 12) do |outer|
    outer.text("Two-way scrolling in a nested layout", size: 18, weight: :bold)
    outer.column(style: GPUI.style(height: 5000, min_height: 5000, background: "#F1F6FF",
                                   border: "#265FA8", padding: 16, justify: :between)) do |vertical|
      vertical.scroll(height: 160, width: [width - 36, 1].max, axis: :horizontal) do |inner|
        inner.row(style: GPUI.style(width: 2000, min_width: 2000, height: 150, padding: 16,
                                    background: "#E7F6E9", border: "#348545", justify: :between)) do |horizontal|
          horizontal.text("Scroll Horizontal")
          horizontal.text("Horizontal midpoint")
          horizontal.text("Horizontal end")
        end
      end
      vertical.text("Scroll Vertical")
      vertical.text("Vertical end")
    end
  end
end
