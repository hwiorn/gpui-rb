require "gpui"

note = GPUI.state("Type here")
status = GPUI.state("Ready")
GPUI.run(title: "Notes") do |ui|
  ui.input(note, multiline: true, wrap: true,
           on_change: ->(text) { status.value = "#{text.size} characters" },
           on_submit: ->(text) { status.value = "Submitted #{text.lines.count} lines" })
  ui.input(status, read_only: true)
end
