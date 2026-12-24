require "gpui"

path = ARGV.first
playing = GPUI.state(false)
repeat = GPUI.state(true)

GPUI.run(title: "Local video") do |ui|
  if path
    ui.video(path, playing: playing.value, loop: repeat.value)
    ui.row do |row|
      row.button(playing.value ? "Pause" : "Play") { playing.value = !playing.value }
      row.button(repeat.value ? "Loop on" : "Loop off") { repeat.value = !repeat.value }
    end
  else
    ui.text("Pass a trusted MP4 or MOV file to play a silent preview.")
  end
end
