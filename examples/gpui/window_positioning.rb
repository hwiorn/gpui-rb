# frozen_string_literal: true

require "gpui"

GPUI.windows do |app|
  # @type var anchors: Array[:top_left | :top_center | :top_right | :left_center | :center | :right_center | :bottom_left | :bottom_center | :bottom_right]
  anchors = %i[top_left top_center top_right left_center center right_center bottom_left bottom_center bottom_right]
  anchors.each do |anchor|
    label = anchor.to_s.tr("_", " ").capitalize
    size = GPUI.state("220 × 132")
    features = GPUI::WindowFeatures.new(kind: :popup, anchor: anchor, background: :transparent,
                                        titlebar: :hidden, focus: false, movable: false)
    app.window(title: label, size: [220, 132], features: features,
               on_resize: ->(w, h) { size.value = "#{w} × #{h}" }) do |ui|
      ui.center(gap: 5, style: GPUI.style(background: "#f1f3f4", border: "#265fa8")) do |card|
        card.text(label, weight: :bold)
        card.text(size.value)
        card.button("Close") { GPUI.desktop.close }
      end
    end
  end
end
