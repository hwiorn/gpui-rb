# frozen_string_literal: true

require "gpui"

value = GPUI.state("")
# @type var empty: Array[String]
empty = []
history = GPUI.state(empty)
# @type var record: ^(String) -> void
record = ->(entry) { history.value = [entry, *history.value].take(10) }

GPUI.run(title: "Keyboard and input", size: [520, 530]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |panel|
    panel.row(style: GPUI.style(justify: :between, align: :center)) do |bar|
      bar.text("Keyboard", weight: :bold, size: 18)
      bar.button("Reset") do
        value.value = ""
        history.value = []
      end
    end
    panel.input(value, placeholder: "Type here...",
                on_change: ->(text) { record.call("Edited · #{text.bytesize} bytes") },
                on_submit: ->(text) { record.call("Submitted · #{text.bytesize} bytes") })
    panel.text("#{value.value.grapheme_clusters.size} graphemes")
    panel.interactive(on_key_down: ->(event) {
      # @type var keys: Array[String]
      keys = []
      keys << "Ctrl" if event.control
      keys << "Alt" if event.alt
      keys << "Shift" if event.shift
      keys << "Meta" if event.platform
      keys << event.key
      record.call(keys.join(" + "))
    }, style: GPUI.style(background: "#f1f3f4", border: "#b8bec6", padding: 12, radius: 4)) do |pad|
      pad.text("Click here to inspect keys and modifiers")
    end
    panel.text("Recent edits and keys", weight: :bold)
    history.value.each { |entry| panel.text(entry) }
  end
end
