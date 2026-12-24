# frozen_string_literal: true

require "gpui"

notes = {
  "Walk.md" => "# Ridge walk\nStart on the east trail.\n## Routes\n- Trail to the lake\n- Return by the bridge",
  "Packing.md" => "# Packing list\n## Essentials\n- Water bottle\n- Sun hat\n- First aid kit"
}
active = GPUI.state("Walk.md")
split = GPUI.state(false)
query = GPUI.state("")
cursor = GPUI.state(0)

GPUI.run(title: "Reading desk", size: [720, 440]) do |ui|
  ui.row(gap: 8) do |tabs|
    notes.each_key do |name|
      tabs.button(name, disabled: name == active.value) do
        active.value = name
        cursor.value = 0
      end
    end
    tabs.button(split.value ? "Single" : "Split") { split.value = !split.value }
  end
  needle = query.value.strip.downcase
  lines = notes.fetch(active.value).lines
  matches = lines.each_index.select do |i|
    !needle.empty? && lines.fetch(i).downcase.include?(needle)
  end
  ui.row(gap: 8) do |tools|
    tools.input(query, placeholder: "Find in note", on_change: ->(_text) { cursor.value = 0 })
    tools.button("Previous", disabled: matches.empty?) { cursor.value = (cursor.value - 1) % matches.size }
    tools.button("Next", disabled: matches.empty?) { cursor.value = (cursor.value + 1) % matches.size }
    if !matches.empty?
      tools.text("Match #{cursor.value + 1} of #{matches.size}")
    elsif !needle.empty?
      tools.text("No matches")
    end
  end
  ui.row(gap: 18) do |panes|
    notes.each do |name, source|
      next unless split.value || name == active.value

      panes.column(gap: 10, style: GPUI.style(width: 330, padding: 12)) do |page|
        source.lines(chomp: true).each_with_index do |line, i|
          heading = line.start_with?("#")
          content = line.sub(/\A#+ /, "").sub(/\A- /, "• ")
          selected = name == active.value && matches[cursor.value] == i
          style = GPUI.style(background: selected ? "#ffe9a8" : "#ffffff")
          page.text(content, size: heading ? 20 : 14, weight: heading ? :bold : :normal, style:)
        end
      end
    end
  end
end
