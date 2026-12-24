# frozen_string_literal: true

require "gpui"

source = <<~'RUBY'
  # An imaginary observatory
  class Sky
    def initialize(city)
      @city = city
    end

    def stars
      ["Vega", "Sirius", "Polaris"]
    end

    def report
      stars.map { |star| "#{@city} · #{star}" }
    end
  end

  night = Sky.new("Seoul")
  puts night.report
RUBY

files = [
  GPUI::Document.new(name: "main.rb", text: source),
  GPUI::Document.new(name: "notes.md", text: "# Night watch\n\nSeoul · 22:15\nObserve Vega and Sirius.\n"),
  GPUI::Document.new(name: "stars.csv", text: "Name,Constellation\nVega,Lyra\nSirius,Canis Major\nPolaris,Ursa Minor\n")
]
limit = 5
samples = files.dup.freeze
next_note = GPUI.state(files.length + 1)
confirm_close = GPUI.state(false)
active = GPUI.state(0)
# @type var short_name: ^(String) -> String
short_name = lambda do |name|
  chars = name.gsub(/[[:cntrl:]]/, " ").grapheme_clusters
  chars.size > 10 ? "#{chars.first(9).join}…" : chars.join
end
position = GPUI.state("")
query = GPUI.state("")
replacement = GPUI.state("")
message = GPUI.state("Ready")
last_search = GPUI.state("")
panel = GPUI.style(background: "#182437", width: 165, padding: 14, radius: 9)
secondary = GPUI.style(color: "#A4B7D5")
accent = GPUI.style(background: "#23574E", color: "#C8FFEC", hover: "#326C60", padding: 7)
inactive = GPUI.style(background: "#223049", hover: "#314561", color: "#C2D1E8", padding: 7)
field = GPUI.style(width: 155, background: "#101A2D", color: "#E7F1FF", radius: 6)
theme = GPUI::Theme.new(background: "#0D1524", color: "#F1F6FF", button: inactive)

view = GPUI::Viewport.new(1110, 810)
GPUI.run(title: "Nightshift  /  Studio", size: view.size, on_resize: view.on_resize, theme: theme) do |ui|
  doc = files.fetch(active.value)
  switch = lambda do |index|
    active.value = index
    confirm_close.value = false
    last_search.value = ""
    message.value = "Opened #{short_name.call(files.fetch(index).name)}"
  end
  close_tab = lambda do
    next unless files.size > 1 && files.fetch(active.value).equal?(doc)

    files.delete_at(active.value)
    switch.call([active.value, files.size - 1].min)
  end
  jump = lambda do
    coordinates = position.value.strip
    unless coordinates.match?(/\A[0-9]{1,9}(:[0-9]{1,9})?\z/)
      message.value = "Use line or line:column"
      next
    end
    parts = coordinates.split(":")
    line = parts.fetch(0).to_i
    column = parts.fetch(1, "1").to_i
    begin
      doc.go_to(line:, column:)
      message.value = "Line #{line}, column #{column}"
    rescue ArgumentError
      message.value = "Invalid line or column"
    end
  end
  # @type var search: ^(bool) -> void
  search = lambda do |previous|
    if previous
      doc.find(query.value) unless last_search.value == query.value
      found = doc.find_previous
    else
      found = last_search.value == query.value ? doc.find_next : doc.find(query.value)
    end
    last_search.value = query.value
    message.value = found ? "Match at character #{found.begin + 1}" : "No matches"
  end
  ui.viewport(view, min_width: 760, min_height: 460, gap: 14, style: GPUI.style(padding: 20)) do |page, width, height|
    sidebar_width = width < 900 ? 148 : 165
    editor_width = width - sidebar_width - 54
    lines = ((height - 236) / 32).clamp(2, 100)
    page.row(gap: 18, style: GPUI.style(align: :center)) do |bar|
      bar.text("Nightshift", size: 22, weight: :bold)
      bar.text("OBSERVATORY   /   #{short_name.call(doc.name)}", size: 13, style: secondary)
      bar.text(doc.dirty? ? "Modified" : "No unsaved changes", size: 13)
      bar.button("Undo", disabled: !doc.undo?) { doc.undo; message.value = "Undone" }
      bar.button("Redo", disabled: !doc.redo?) { doc.redo; message.value = "Redone" }
      bar.button("Save", style: accent, tooltip: "Save a checkpoint in memory only") { doc.save; message.value = "Saved in memory" }
    end
    page.row(gap: 14) do |body|
      body.column(gap: 12, style: panel.merge(GPUI.style(width: sidebar_width))) do |sidebar|
        sidebar.text("EXPLORER", size: 12, weight: :bold, style: secondary)
        sidebar.button("New", disabled: files.size >= limit, style: accent) do
          files << GPUI::Document.new(name: "note-#{next_note.value}.md")
          next_note.value += 1
          switch.call(files.length - 1)
        end
        sidebar.button("Import…", disabled: files.size >= limit) do
          GPUI.desktop.choose_paths(prompt: "Open UTF-8 text") do |paths|
            if !paths || paths.empty?
              message.value = "Import cancelled"
            elsif paths.size != 1 || files.size >= limit
              message.value = "Cannot open another document"
            else
              begin
                imported = GPUI::Document.import(path: paths.fetch(0))
                files << imported
                switch.call(files.length - 1)
              rescue ArgumentError, EncodingError, IOError, SystemCallError
                message.value = "Import failed: use UTF-8 text up to 1 MiB"
              end
            end
          end
        end
        sidebar.button("Export copy…") do
          GPUI.desktop.save_path(directory: ".", name: "copy.txt") do |path|
            if path
              begin
                bytes = doc.export_copy(path: path)
                message.value = "Exported #{bytes} bytes"
              rescue Errno::EEXIST
                message.value = "File exists · choose a new name"
              rescue ArgumentError, EncodingError, IOError, SystemCallError
                message.value = "Export failed · check size and permissions"
              end
            else
              message.value = "Export cancelled"
            end
          end
        end
        if confirm_close.value
          sidebar.text("Close buffer?", weight: :bold)
          sidebar.button("Discard", style: GPUI.style(color: "#FFADB3", background: "#462535")) { close_tab.call }
          sidebar.button("Cancel") { confirm_close.value = false }
        else
          sidebar.button("Close tab", disabled: files.size == 1) do
            if doc.dirty? || doc.undo? || doc.redo?
              confirm_close.value = true
            else
              close_tab.call
            end
          end
        end
        sidebar.text("GO TO", size: 12, weight: :bold, style: secondary)
        sidebar.input(position, placeholder: "Line:Column", style: field.merge(GPUI.style(width: sidebar_width - 28)),
                      on_submit: ->(_) { jump.call })
        sidebar.button("Go", tooltip: "Line or line:column, starting at 1") { jump.call }
        sidebar.text("IN MEMORY", size: 12, style: secondary)
        sidebar.text("#{files.size} / #{limit} documents", size: 13)
        sidebar.text("UTF-8 · ≤ 1 MiB", size: 12, style: secondary)
      end
      body.column(gap: 12, style: GPUI.style(width: editor_width)) do |workspace|
        workspace.row(gap: 6) do |tabs|
          files.each_with_index do |file, i|
            label = samples.include?(file) ? file.name : "#{i + 1} · #{short_name.call(file.name)}"
            tab = i == active.value ? accent : inactive
            tabs.button(label, tooltip: file.name.strip.empty? ? "Untitled" : file.name,
                        style: tab.merge(GPUI.style(max_width: editor_width / files.size - 6, truncate: true))) { switch.call(i) }
          end
        end
        search_field = field.merge(GPUI.style(width: ((editor_width - 310) / 2).clamp(90, 155)))
        workspace.row(gap: 8, style: GPUI.style(align: :center)) do |tools|
          tools.input(query, placeholder: "Find", style: search_field,
                      on_submit: ->(s) { search.call(false) unless s.empty? })
          tools.button("Previous", disabled: query.value.empty?) { search.call(true) }
          tools.button("Next", disabled: query.value.empty?) { search.call(false) }
          tools.input(replacement, placeholder: "Replace with", style: search_field)
          tools.button("Replace", disabled: !doc.selection&.first || doc.selection&.begin == doc.selection&.end || query.value.empty? || query.value != last_search.value) do
            doc.replace(replacement.value)
            message.value = "Replaced one match"
          end
          tools.button("All", disabled: query.value.empty?) do
            count = doc.replace_all(query.value, replacement.value)
            message.value = "#{count} replacements"
          end
        end
        # Preserve graphemes if a syntax token ends inside a combining sequence.
        # @type var highlighter: GPUI::highlighter
        highlighter = lambda do |text, spans|
          parts = text.split(/(#[^\n]*|"[^"\n]*"|\b(?:def|class|end|new|puts)\b)/)
          if parts.size > 4096 || parts.sum { |part| part.grapheme_clusters.size } != text.grapheme_clusters.size
            spans.span(text)
          else
            parts.each do |part|
              next if part.empty?
              if part.start_with?("#")
                spans.span(part, color: "#98B0CF", italic: true)
              elsif part.start_with?('"')
                spans.span(part, color: "#93E7BB")
              elsif %w[def class end new puts].include?(part)
                spans.span(part, color: "#D7ACFF", weight: :bold)
              else
                spans.span(part)
              end
            end
          end
        end
        workspace.input(doc, placeholder: "Document text", multiline: true, visible_lines: lines, line_numbers: true, wrap: true,
                        style: GPUI.style(background: "#152135", color: "#DFE9F8", font: "Menlo", radius: 7),
                        on_change: ->(_) { message.value = "Editing" },
                        highlights: doc.text.bytesize <= 262_144 ? highlighter : nil)
        workspace.row(gap: 24) do |status|
          status.text(message.value, weight: :bold, style: GPUI.style(color: "#96EAC5"))
          status.text("#{doc.line_count} lines   /   #{doc.text.grapheme_clusters.size} characters", style: secondary)
          status.text("UTF-8    •    Soft wrap", style: secondary)
        end
      end
    end
  end
end
