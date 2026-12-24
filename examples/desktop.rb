# frozen_string_literal: true

require "gpui"

note = GPUI.state("Welcome")
status = GPUI.state("Drop files or choose a path")

GPUI.run(title: "Notes", app_id: "org.example.gpui.notes", app_name: "Notes") do |ui|
  ui.input(note, multiline: true, wrap: true)
  ui.row(gap: 8) do |bar|
    bar.button("Copy") do
      GPUI.desktop.copy(note.value)
      GPUI.desktop.notify("Copied")
    end
    bar.button("Paste") { GPUI.desktop.paste { |text| note.value = text if text } }
    bar.button("Choose files") do
      GPUI.desktop.choose_paths(multiple: true) { |paths| status.value = paths.join(", ") if paths }
    end
    bar.button("System notification") do
      GPUI.desktop.system_notification("Notes", tag: "note", body: "Your note is open.",
                                       actions: { "show" => "Show window" }) do |id|
        GPUI.desktop.activate if id == "show"
      end
    end
  end
  ui.file_drop(on_drop: ->(paths) { status.value = paths.join(", ") }) do |area|
    area.text(status.value)
  end
end
