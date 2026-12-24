# frozen_string_literal: true

require "gpui"

paper = "#F6F5EF"
ink = "#193E37"
green = "#16634F"
theme = GPUI::Theme.new(background: paper, color: ink, button: GPUI.style(
  background: "#FFFFFF", color: ink, hover: "#E8EFE8", border: "#DFE4DD",
  radius: 12, padding: 10, min_height: 44, text_align: :center
))
primary = GPUI.style(background: green, color: "#FFFFFF", hover: "#0B4E40", border: green, text_align: :center)
muted = GPUI.style(color: "#50675F")
between = GPUI.style(align: :center, justify: :between)
card = GPUI.style(background: "#FFFFFF", radius: 18, padding: 16)
nav = GPUI::Navigation.new(:list, routes: [:list, :edit, :new])
tasks = GPUI.state(["Walk by the river", "Sketch the new layout", "Book a studio", "Pick up flowers"])
done = GPUI.state([true, false, true, false])
filter = GPUI.state("All")
draft = GPUI.state("")
editing = GPUI.state(-1)

GPUI.run(title: "Daybook", size: [400, 680], resizable: false, theme: theme) do |ui|
  revision = nav.revision
  ui.column(gap: 18, style: GPUI.style(padding: 20, width: 400)) do |page|
    if nav.current == :list
      page.row(style: between) do |bar|
        bar.text("Today", size: 30, weight: :bold)
        bar.button("New task", style: primary) do
          if nav.push(:new, revision:)
            draft.value = ""
            editing.value = -1
          end
        end
      end
      completed = done.value.count(true)
      total = tasks.value.length
      page.column(gap: 12, style: GPUI.style(background: ink, padding: 18, radius: 18)) do |summary|
        summary.text("#{completed} of #{total} tasks done", size: 19, weight: :bold, style: GPUI.style(color: "#FFFFFF"))
        summary.row(style: GPUI.style(height: 8, radius: 4, background: "#427164")) do |track|
          if completed.positive?
            track.column(style: GPUI.style(width: 324 * completed / total, height: 8, radius: 4, background: "#BCE595")) {}
          end
        end
      end
      page.scroll(height: 370, gap: 10) do |list|
        visible = tasks.value.each_index.select do |i|
          filter.value == "All" || done.value[i] == (filter.value == "Done")
        end
        if visible.empty?
          list.column(gap: 8, style: card) do |empty|
            empty.text("Nothing here yet", size: 20, weight: :bold)
            empty.text("Add a task or choose another view.", style: muted)
          end
        end
        visible.each do |i|
          list.row(gap: 8, style: between) do |row|
            row.button(tasks.value.fetch(i), tooltip: tasks.value.fetch(i),
                       style: GPUI.style(width: 232, min_height: 54, padding_y: 15, text_align: :left, truncate: true)) do
              if nav.push(:edit, revision:)
                editing.value = i
                draft.value = tasks.value.fetch(i)
              end
            end
            row.button(done.value[i] ? "Reopen" : "Mark done",
                       style: GPUI.style(width: 114, background: done.value[i] ? "#D9EBD9" : "#FFFFFF")) do
              next unless revision == nav.revision

              done.value = done.value.dup.tap { |flags| flags[i] = !flags[i] }
            end
          end
        end
      end
      page.row(gap: 6) do |tabs|
        ["All", "Open", "Done"].each do |name|
          style = filter.value == name ? primary : GPUI.style
          tabs.button(name, style: style.merge(GPUI.style(width: 116))) { filter.value = name }
        end
      end
    else
      index = editing.value
      page.row(style: between) do |bar|
        bar.button("Back") { nav.back(revision:) }
        bar.text(index.negative? ? "New task" : "Task details", size: 22, weight: :bold)
      end
      page.column(gap: 12, style: card) do |fields|
        fields.text("Task name", weight: :bold)
        fields.input(draft, placeholder: "What needs doing?", multiline: true, wrap: true, visible_lines: 3)
        fields.text("#{draft.value.strip.length} / 40 characters", style: muted)
      end
      page.button("Save", disabled: !draft.value.strip.length.between?(1, 40), style: primary) do
        next unless nav.reset(revision:)

        if index.negative?
          tasks.value = [draft.value.strip] + tasks.value
          done.value = [false] + done.value
          filter.value = "All"
        else
          tasks.value = tasks.value.dup.tap { |titles| titles[index] = draft.value.strip }
        end
      end
      unless index.negative?
        page.button(done.value[index] ? "Reopen" : "Mark done") do
          next unless nav.reset(revision:)

          done.value = done.value.dup.tap { |flags| flags[index] = !flags[index] }
        end
        page.button("Delete", style: GPUI.style(color: "#A23832", hover: "#FCEBE4")) do
          next unless nav.reset(revision:)

          tasks.value = tasks.value.dup.tap { |titles| titles.delete_at(index) }
          done.value = done.value.dup.tap { |flags| flags.delete_at(index) }
        end
      end
    end
  end
end
