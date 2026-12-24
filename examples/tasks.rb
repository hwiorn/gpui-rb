require "gpui"

elapsed = GPUI.state(0)
output = GPUI.state("Ready")
GPUI.run(title: "Tasks", on_open: -> {
  GPUI.tasks.every(1) { elapsed.value += 1 }
}) do |ui|
  ui.text("Elapsed: #{elapsed.value}s")
  ui.text(output.value)
  ui.button("Read file") do
    GPUI.tasks.async { File.read(__FILE__) }
        .on_success { |body| output.value = body.lines.first.to_s }
        .on_error { |error| output.value = error.message }
  end
end
