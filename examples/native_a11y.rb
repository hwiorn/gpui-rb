# frozen_string_literal: true

require "gpui"

volume = GPUI.state(4)
channel = GPUI.state("left")
increase = -> { volume.value += 1 if volume.value < 10 }
decrease = -> { volume.value -= 1 if volume.value > 0 }

GPUI.run(title: "Audio levels", size: [420, 260]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 24)) do |panel|
    panel.text("Monitor mix", size: 22, weight: :bold)
    control = GPUI::Accessibility.node(:slider, label: "Master volume", numeric_value: volume.value,
                                      min: 0, max: 10, step: 1, orientation: :horizontal,
                                      actions: { increment: increase, decrement: decrease })
    panel.row(gap: 8) do |row|
      row.button("Lower", disabled: volume.value.zero?, &decrease)
      row.button("Volume: #{volume.value} / 10", a11y: control, &increase)
      row.button("Raise", disabled: volume.value == 10, &increase)
    end
    # @type var select: ^(GPUI::Accessibility::Request) -> void
    select = ->(request) { channel.value = request.target_id || "left" }
    left = GPUI::Accessibility.node(:meter, id: "left", label: "Left", min: 0, max: 10, numeric_value: volume.value,
                                    requests: { focus: select })
    right = GPUI::Accessibility.node(:meter, id: "right", label: "Right", min: 0, max: 10, numeric_value: volume.value,
                                    requests: { focus: select })
    meters = GPUI::Accessibility.node(:group, id: "meters", label: "Levels", active_child: channel.value, children: [left, right])
    lower = GPUI::Accessibility.node(:button, id: "lower", label: "Lower volume", disabled: volume.value.zero?,
                                    actions: { click: decrease })
    output = GPUI::Accessibility.node(:group, label: "Stereo output", children: [meters, lower])
    panel.accessible(output) { |box| box.text("Stereo output   L #{volume.value}    R #{volume.value}    Selected: #{channel.value}") }
  end
end
