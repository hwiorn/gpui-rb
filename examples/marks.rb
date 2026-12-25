# Try canvas marks, click details, the window cursor and window placement by hand.
require "gpui"

mark = '<svg viewBox="0 0 24 24"><path d="M12 2l3 7h7l-6 4 2 8-6-5-6 5 2-8-6-4h7z"/></svg>'.freeze
# Four pixels as PNM: red, green, blue and yellow.
pixels = "P6 2 2 255\n\xFF\x00\x00\x00\xA0\x00\x00\x00\xFF\xFF\xD0\x00".b.freeze

clicked = GPUI.state("Click or press the button")
cursor = GPUI.state(:normal)
frame = GPUI.state("Not asked yet")

GPUI.run(title: "Marks and details", size: [560, 620]) do |ui|
  ui.scroll(height: 600) do |page|
    page.text("Canvas marks", weight: :bold)
    page.canvas(width: 500, height: 190) do |pen|
      pen.rect(0, 0, 500, 190, fill: "#f1f3f4")
      pen.rect(12, 12, 90, 60, fill: "#ffffff", radius: 8, border_width: 2, border_color: "#265fa8")
      pen.rect(114, 12, 90, 60, border_width: 2, border_color: "#b3261e", border_style: :dashed)
      pen.rect(216, 12, 90, 60, fill: "#ffffff", border_width: [1, 1, 6, 1], border_color: "#188038")

      pen.svg(320, 12, 60, 60, mark, color: "#f29900")
      pen.svg(400, 12, 60, 60, mark, color: "#265fa8", rotation: 36, opacity: 0.6)

      pen.text(12, 92, "Underlined", color: "#202124", decoration: :underline)
      pen.text(130, 92, "Mispelled", color: "#202124", decoration: :underline, decoration_style: :wavy, decoration_color: "#b3261e")
      pen.text(240, 92, "Removed", color: "#5f6368", decoration: :strikethrough)
      pen.underline(340, 104, 120, color: "#188038", thickness: 2, wavy: true)

      # A layer paints all its boxes before its text, so this label stays readable although the box comes later.
      pen.circle(60, 154, 24, fill: "#b3261e")
      pen.layer do |top|
        top.text(72, 146, "Layer", color: "#ffffff")
        top.rect(60, 134, 90, 40, fill: "#265fa8", radius: 6)
      end
    end

    page.text("Clicks", weight: :bold)
    page.text(clicked.value)
    page.button("Click me") do |click|
      place = [click.x, click.y].map { |value| value&.round || "?" }.join(", ")
      first = ", which also activated the window" if click.first_focus
      clicked.value = click.key ? "Key #{click.key} at #{place}" : "Mouse at #{place}, click #{click.click_count}#{first}"
    end

    page.text("Window", weight: :bold)
    page.text("Window cursor: #{cursor.value}")
    page.row(gap: 8) do |row|
      row.button("Crosshair cursor") do
        GPUI.desktop.window_cursor = :crosshair
        cursor.value = :crosshair
      end
      row.button("Normal cursor") do
        GPUI.desktop.window_cursor = nil
        cursor.value = :normal
      end
      row.button("Maximize") { GPUI.desktop.maximize }
      row.button("Describe window") do
        GPUI.desktop.window_info do |info|
          tiled = info.tiled.empty? ? "none" : info.tiled.join(", ")
          frame.value = "Frame: #{info.decorations}, returns to: #{info.restore&.join(', ') || 'unknown'}, " \
                        "inner: #{info.inner&.join(', ')}, tiled: #{tiled}"
        end
      end
    end
    page.text(frame.value)

    page.text("Images and text", weight: :bold)
    page.image_bytes(pixels, style: GPUI.style(width: 48, height: 48))
    page.text("Oblique text", style: GPUI.style(italic: :oblique))
  end
end
