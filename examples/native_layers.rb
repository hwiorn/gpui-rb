# frozen_string_literal: true
require "gpui"

reverse = GPUI.state(false)
cursor = GPUI.state(90.0)
position = GPUI.state("90")
measured = GPUI.state("Waiting for layout")
GPUI.run(title: "Layer inspector", size: [520, 460]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 16)) do |stack|
    stack.button(reverse.value ? "Prepaint left first" : "Prepaint right first") { reverse.value = !reverse.value }
    stack.text(measured.value)
    report = ->(boxes) do
      # @type var boxes: Array[GPUI::PaintBounds]
      label = boxes.map { |b| "#{b.width.round} x #{b.height.round}" }.join("   /   ")
      measured.value = label unless label == measured.value
    end
    stack.div(display: :row, gap: 8, image_cache: :panels,
              prepaint_order: ->(n) { reverse.value ? (0...n).to_a.reverse : (0...n).to_a },
              on_children_prepainted: report) do |row|
      [160, 220].each do |width|
        row.measured_canvas(style: GPUI.style(width: width, height: 92),
                            prepaint: ->(box) { box.width / 2.0 }) do |pen, bounds, mid|
          pen.rect(0, 0, bounds.width, bounds.height, fill: "#f1f3f4")
          pen.circle(mid, bounds.height / 2.0, 22, fill: "#265fa8")
        end
      end
    end
    stack.container_query(width: 380, height: 180, fractional: true) do |box, w, h|
      box.text(format("Container: %.2f by %.2f — click to move the marker", w, h))
      box.input(position, placeholder: "Horizontal position (px)", on_submit: ->(text) {
        value = Float(text, exception: false)
        cursor.value = value if value && value.finite?
      })
      box.interactive(on_press: ->(event) {
        cursor.value = event.x
        position.value = event.x.round.to_s
      }) do |area|
        area.measured_canvas(style: GPUI.style(width: 380, height: 36),
                             prepaint: ->(bounds) { cursor.value.clamp(0.0, bounds.width) }) do |pen, bounds, x|
          pen.rect(0, 0, bounds.width, bounds.height, fill: "#f1f3f4")
          pen.line(x, 0, x, bounds.height, color: "#265fa8", width: 2)
        end
      end
      box.uniform_list(count: 9, height: 56, width: w.round.clamp(1, 380), row_height: :auto) do |row, index|
        target = index * 45
        row.button("Set marker to #{target} px") do
          cursor.value = target.to_f
          position.value = target.to_s
        end
      end
    end
    stack.deferred(priority: 5) do |layer|
      layer.anchored(x: 480, y: 398, fit: :snap, margin: [8, 16, 24, 32]) do |tip|
        tip.text("Snap to edges", style: GPUI.style(background: "#e3e7eb", padding: 6))
      end
    end
  end
end
