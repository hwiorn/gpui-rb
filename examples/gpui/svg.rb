# frozen_string_literal: true

require "gpui"

large = GPUI.state(false)
angle = GPUI.state(0)
source = File.join(File.dirname(__FILE__), "media", "sail-0.svg")
GPUI.run(title: "Three sails", size: [360, 300]) do |ui|
  ui.center(gap: 24) do |page|
    page.row(gap: 24) do |sails|
      size = large.value ? 80 : 32
      ["#D24947", "#208453", "#2862C0"].each do |color|
        sails.svg(source, tint: color, rotation: angle.value, style: GPUI.style(width: size, height: size))
      end
    end
    page.row(gap: 10) do |tools|
      tools.button(large.value ? "Reduce" : "Enlarge") { large.value = !large.value }
      tools.button("Rotate") { angle.value = (angle.value + 45) % 360 }
    end
  end
end
