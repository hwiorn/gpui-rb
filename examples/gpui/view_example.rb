# frozen_string_literal: true

require "gpui"

name = GPUI.state("")
email = GPUI.state("me@example.com")
bio = GPUI.state("")
owned = GPUI::Document.new(name: "Owned", text: "editable")
notes = GPUI::Document.new(name: "Notes", text: "multi\nline")

# @type var editor: ^(GPUI::Builder, GPUI::Document, bool) -> void
editor = lambda do |parent, document, multiline|
  parent.row(gap: 12, style: GPUI.style(align: :center)) do |row|
    row.input(document, placeholder: document.name, multiline: multiline, visible_lines: multiline ? 3 : nil,
              style: GPUI.style(width: 320, color: multiline ? "#4936aa" : "#202124"))
    row.column do |controls|
      controls.row do |actions|
        actions.button("Start") { document.go_to(line: 1) }
        actions.button("End") do
          last = document.text.rpartition("\n").last
          document.go_to(line: document.line_count, column: last.grapheme_clusters.size + 1)
        end
      end
      position = document.selection
      controls.text(position ? "Cursor @ #{position.begin}" : "#{document.text.grapheme_clusters.size} graphemes")
    end
  end
end

GPUI.run(title: "Composing editors", size: [590, 510]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 18, background: "#f1f3f4")) do |form|
    form.text("Single lines · string states", weight: :bold)
    form.input(name, placeholder: "Name", style: GPUI.style(width: 320))
    form.input(email, placeholder: "Email", style: GPUI.style(width: 320, color: "#494949"))
    form.text("Document · last cursor jump", weight: :bold)
    editor.call(form, owned, false)
    form.text("Text areas · string state and document", weight: :bold)
    form.input(bio, placeholder: "Bio", multiline: true, visible_lines: 3)
    editor.call(form, notes, true)
  end
end
