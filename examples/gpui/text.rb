# frozen_string_literal: true

require "gpui"

families = ["Lilex", ".SystemUIFont", "Menlo", "Monaco", "Courier New"]
index = GPUI.state(0)
glyphs = "1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyzẞſßðÞþαβΓγΔδηθικΛλμνξπτυφχψ∂авЖжЗзКклмНнРрУуфчьыЭэЯя".chars +
         %w[ij öẋ ., ⣝⣑ ~ * _ ^ ` ' ( { « # & @ $ ¢ % | ? ¶ µ ❮ <= != == -- ++ => -> 🏀 🎊 😍 ❤️ 👍 👎]

GPUI.run(title: "Typography", size: [820, 720]) do |ui|
  family = families.fetch(index.value)
  ui.row(style: GPUI.style(align: :center)) do |bar|
    bar.button(family) { index.value = (index.value + 1) % families.size }
    bar.text("Next font · missing families use system fallback")
  end
  ui.scroll(height: 630, gap: 6, style: GPUI.style(font: family)) do |page|
    page.text("CJK: 字 · 語 · 한")
    page.text("Kana: が / か\u3099    Hangul: 각 / \u1100\u1161\u11a8")
    page.text("Emoji: 😀 ❤️ ❤︎ 👍🏽 🇯🇵 1️⃣ 👩‍💻 👨‍👩‍👧‍👦")
    cell = GPUI.style(text_align: :center, padding: 3, background: "#f1f3f4")
    page.grid(columns: 16, gap: 3) do |grid|
      glyphs.each { |glyph| grid.text(glyph, size: 21, style: cell) }
    end
    [10, 12, 14, 17, 20, 24, 29, 35, 42].each do |size|
      ["#ffffff", "#202124"].each do |background|
        ink = background == "#ffffff" ? "#202124" : "#ffffff"
        page.text("The quick brown fox jumps over the lazy dog", size: size,
                  style: GPUI.style(color: ink, background: background, padding: 6))
      end
    end
  end
end
