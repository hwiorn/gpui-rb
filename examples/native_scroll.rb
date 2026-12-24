# frozen_string_literal: true

require "gpui"

book = GPUI::ScrollHandle.new
chapter = book.anchor
heading = GPUI.style(color: "#265fa8", padding_y: 6)

GPUI.run(title: "Reading position", size: [510, 380]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |body|
    body.row(gap: 6) do |bar|
      bar.button("Start") { book.set_offset(x: 0, y: 0) }
      bar.button("Chapter 4") { chapter.scroll_to }
      bar.button("End") { book.scroll_to_bottom }
    end
    body.scroll(height: 244, handle: book, gap: 12, restrict_scroll_to_axis: true) do |pages|
      8.times do |i|
        pages.column(gap: 6) do |section|
          if i == 3
            section.scroll_anchor(chapter) { |marker| marker.text("Chapter 4", weight: :bold, style: heading) }
          else
            section.text("Chapter #{i + 1}", weight: :bold, style: heading)
          end
          section.text("Field notes from station #{i + 1}.")
          section.text("Temperature: #{18 + i} C    Wind: #{10 + i * 3} km/h")
        end
      end
    end
    position = book.snapshot
    if position
      body.text("Offset #{position.offset[1].round} px · #{position.children_count} chapters")
    else
      body.text("Waiting for measured bounds")
    end
  end
end
