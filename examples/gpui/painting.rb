# frozen_string_literal: true
require "gpui"

# @type var strokes: Array[Array[[Float, Float]]]
strokes = []
drawing_points = GPUI.state(0)
dashed = GPUI.state(false)
# @type var finish_stroke: GPUI::pointer_handler
finish_stroke = ->(event) { drawing_points.value = 0 if event.button == :left }
GPUI.run(title: "Painting", size: [960, 660]) do |ui|
  ui.row(gap: 10, style: GPUI.style(align: :center, padding: 8)) do |bar|
    bar.button(dashed.value ? "Solid" : "Dashed") { dashed.value = !dashed.value }
    bar.button("Scribble") do
      drawing_points.value = 0
      strokes.clear
      random = Random.new(0x9e3779b9)
      30.times do
        x = 40 + random.rand * 860
        y = 80 + random.rand * 440
        a = random.rand * 2 * Math::PI
        # @type var path: Array[[Float, Float]]
        path = [[x, y]]
        120.times do
          a += (random.rand - 0.5) * 1.2
          x += Math.cos(a) * 12
          y += Math.sin(a) * 12
          a = Math::PI - a unless x.between?(40, 900)
          a = -a unless y.between?(80, 520)
          x = x.clamp(40.0, 900.0)
          y = y.clamp(80.0, 520.0)
          path << [x, y]
        end
        strokes << path
      end
    end
    bar.button("Grid") do
      drawing_points.value = 0
      strokes.clear
      55.times { |i| strokes << [[40.0, 80.0 + i * 8], [900.0, 80.0 + i * 8]] }
      108.times { |i| strokes << [[40.0 + i * 8, 80.0], [40.0 + i * 8, 520.0]] }
    end
    bar.button("Clear") { strokes.clear; drawing_points.value = 0 }
    bar.text("Drag to draw · Shift locks an axis · #{strokes.size} strokes")
    bar.text("#{drawing_points.value} points") if drawing_points.value.positive?
  end
  ui.interactive(on_press: ->(e) do
                   if e.button == :left
                     strokes << [[e.x, e.y]]
                     drawing_points.value = 1
                   end
                 end,
                 on_move: ->(e) do
                   if e.button != :left
                     drawing_points.value = 0 if drawing_points.value.positive?
                   elsif drawing_points.value.positive? && !strokes.empty?
                     current = strokes.fetch(-1)
                     x, y = e.x, e.y
                     x0, y0 = current.fetch(0)
                     if e.shift
                       if (x - x0).abs > (y - y0).abs
                         y = y0
                       else
                         x = x0
                       end
                     end
                     if current.size < 4096
                       current << [x, y]
                       drawing_points.value = current.size
                     end
                   end
                 end, on_release: finish_stroke, on_release_out: finish_stroke) do |area|
    area.canvas(width: 940, height: 560) do |c|
      %w[#ff0000 #0000ff #00ff00 #000000].each_with_index do |color, i|
        c.rect(30 + i * 100, 30, 80, 80, fill: "#000000")
        c.rect(50 + i * 100, 50, 80, 80, fill: color, opacity: 0.5)
      end
      [500,540].each { |x| c.rect(x, 55, 60, 60, fill: "#ff0000", radius: 30, opacity: 0.5) }
      c.polygon([[145,185],[68,280],[124,280],[92,362],[201,241],[141,241]], fill: "#facc15")
      c.gradient_polygon([[350,200],[370,260],[430,260],[380,300],[400,360],[350,320],[300,360],[320,300],[270,260],[330,260]],
                         from: "#facc15", to: "#d56d0c", angle: 180, start: 0.7, space: :oklab)
      c.gradient_path(from: "#0000ff", to: "#ff0000", start: 0.4, angle: 180) do |path|
        path.move_to(450, 280)
        path.curve_to(530, 230, 450, 230)
        path.line_to(570, 230)
        path.curve_to(650, 280, 650, 230)
        path.close
      end
      %w[#3b82f6 #db4437 #209742 #fbc10a].each_with_index do |color, i|
        a = i * Math::PI / 2
        b = a + Math::PI / 2
        c.path(fill: color) do |path|
          path.move_to(775, 255)
          path.line_to(775 + 96 * Math.cos(a), 255 + 96 * Math.sin(a))
          path.arc_to(775 + 96 * Math.cos(b), 255 + 96 * Math.sin(b), rx: 96, ry: 96)
          path.close
        end
      end
      # @type var wave: Array[[Float, Float]]
      wave = []
      420.times { |i| wave << [40.0 + 2 * i, 440 + 24 * Math.sin(i * 0.1)] }
      c.polyline(wave, color: "#265fa8")
      strokes.each do |stroke|
        next if stroke.size < 2

        if dashed.value
          c.polyline(stroke, color: "#202124", dash: [4, 2])
        else
          c.polyline(stroke, color: "#202124")
        end
      end
    end
  end
end
