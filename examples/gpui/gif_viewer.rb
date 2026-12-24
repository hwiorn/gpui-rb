# frozen_string_literal: true

require "gpui"

playing = GPUI.state(true)
art = File.join(File.dirname(__FILE__), "media")
frame = GPUI.style(width: 480, height: 300, radius: 12)

GPUI.run(title: "Daylight", size: [560, 420]) do |ui|
  ui.center(gap: 16) do |viewer|
    if playing.value
      viewer.gif(File.join(art, "daylight.gif"), style: frame)
    else
      viewer.image(File.join(art, "ridge-03.png"), style: frame)
    end
    viewer.button(playing.value ? "Show still" : "Animate") { playing.value = !playing.value }
  end
end
