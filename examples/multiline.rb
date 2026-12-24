require "gpui"

note = GPUI.state("Hello, world!\nWrite your first note here.")
GPUI.run(title: "Notes") do |ui|
  ui.input(note, multiline: true, placeholder: "Write a note")
end
