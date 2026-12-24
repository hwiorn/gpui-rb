# frozen_string_literal: true
require "gpui"

GPUI.run(title: "Shadow examples", size: [1000, 800]) do |ui|
  ui.scroll(height: 760, gap: 16, style: GPUI.style(padding: 18, background: "#f1f3f4")) do |list|
    # @type var samples: Array[[String, Integer, Integer, Integer, Integer, Integer, Symbol]]
    samples = []
    ["Square", "Rounded 4", "Rounded 8", "Rounded 16", "Circle"].each_with_index do |label, i|
      samples << [label, [0,4,8,16,32].fetch(i), 8, 0, 0, 4, :drop]
    end
    ["None", "2X Small", "Extra Small", "Small", "Medium", "Large", "Extra Large", "2X Large"].each_with_index do |label, i|
      samples << [label, 8, [0,1,2,4,6,15,25,50].fetch(i), 0, 0, i * 2, i.zero? ? :none : :drop]
    end
    [0, 2, 4, 8, 16].each { |b| samples << ["Blur #{b}", 8, b, 0, 0, 0, :drop] }
    [8, 0, 16].each do |r|
      prefix = r.zero? ? "Square " : (r == 16 ? "Rounded Large " : "")
      [0, 2, 4, 8, 16].each do |s|
        next if r != 8 && (s == 2 || s == 4)

        samples << ["#{prefix}Spread #{s}", r, 8, s, 0, 0, :drop]
      end
      %w[Left Right Top Bottom].each_with_index do |label, i|
        samples << [prefix + label, r, 8, 0, [-10,10,0,0].fetch(i), [0,0,-10,10].fetch(i), :drop]
      end
    end
    samples << ["Circle Multiple", 32, 8, 2, -6, -6, :multiple]
    samples << ["Square Multiple", 0, 8, 2, -6, -6, :multiple]
    samples << ["Rounded Large Multiple", 16, 8, 2, -6, -6, :multiple]
    samples << ["Inset basic", 0, 12, 0, 0, 0, :inset]
    samples << ["Inset offset", 4, 8, 0, 4, 5, :inset]
    samples << ["Inset spread", 4, 4, 8, 0, 0, :inset]
    samples << ["Inset rounded", 16, 10, 2, 0, 0, :inset]
    samples << ["Inset sharp", 4, 0, 6, 0, 0, :inset]
    samples << ["Drop + Inset", 8, 12, 0, 0, 5, :both]
    samples.each_slice(5) do |group|
      list.row(gap: 10) do |row|
        group.each do |label, r, blur, spread, dx, dy, mode|
          row.column(style: GPUI.style(align: :center)) do |card|
            # @type var shadows: Array[GPUI::Shadow]
            shadows = []
            unless mode == :none || mode == :inset
              shadows << GPUI.shadow(color: mode == :multiple ? "#d82b5552" : "#00000052",
                                     dx:, dy:, blur:, spread:)
            end
            if mode == :multiple
              shadows << GPUI.shadow(color: "#265fa899", dx: 6, dy: 6, blur: 8, spread: 2)
            end
            if mode == :inset || mode == :both
              shadows << GPUI.shadow(color: "#00000073", dx:, dy:, blur: mode == :both ? 4 : blur,
                                     spread:, inset: true)
            end
            card.center(style: GPUI.style(width: 178, height: 142)) do |slot|
              slot.div(style: GPUI.style(width: 64, height: 64, radius: r, background: "#FFFFFF", shadow: shadows,
                                         hover: GPUI.style(border: "#265FA8", border_width: 2)))
            end
            card.text(label, size: 12)
          end
        end
      end
    end
  end
end
