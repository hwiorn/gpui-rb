# frozen_string_literal: true

require "gpui"

tasks = GPUI.state(["Review sketches #design due:today", "Order paper #office"])
# @type var done: GPUI::State[Array[Integer]]
done = GPUI.state([])
draft = GPUI.state("")
query = GPUI.state("")
view = GPUI.state("Inbox")
message = GPUI.state("Use #tags and due:today. This session only.")
capture = lambda do |raw|
  if raw.split.all? { |word| word.start_with?("#") || word == "due:today" }
    message.value = "Enter a task title."
    next
  end
  tasks.value = tasks.value + [raw.strip]
  draft.value = ""
  query.value = ""
  view.value = "Inbox"
  message.value = "Captured in Inbox."
end

GPUI.run(title: "Task capture", size: [640, 500]) do |ui|
  ui.text("Quick capture", size: 22, weight: :bold)
  ui.row(gap: 8) do |bar|
    bar.input(draft, placeholder: "Capture task", on_submit: capture, style: GPUI.style(width: 440))
    bar.button("Add") { capture.call(draft.value) }
  end
  ui.text(message.value)
  ui.row(gap: 8) do |tabs|
    %w[Inbox Today Completed].each do |name|
      tabs.button(name, disabled: name == view.value) { view.value = name }
    end
    tabs.input(query, placeholder: "Search tasks")
  end
  visible = tasks.value.each_index.select do |i|
    raw = tasks.value.fetch(i)
    raw.downcase.include?(query.value.downcase) &&
      done.value.include?(i) == (view.value == "Completed") &&
      (view.value != "Today" || raw.split.include?("due:today"))
  end
  ui.text("#{view.value}: #{visible.size}", weight: :bold)
  ui.scroll(height: 290) do |list|
    visible.each do |i|
      tags, words = tasks.value.fetch(i).split.partition { |word| word.start_with?("#") || word == "due:today" }
      list.row(gap: 12) do |row|
        if done.value.include?(i)
          row.button("Reopen") { done.value = done.value - [i] }
        else
          row.button("Complete") { done.value = done.value + [i] }
        end
        row.text(words.join(" "))
        row.text(tags.join(" "), style: GPUI.style(color: "#265fa8")) unless tags.empty?
      end
    end
  end
end
