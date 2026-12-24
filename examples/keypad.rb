require "gpui"

pressed = GPUI.state("Tab here and press a key")
GPUI.run(title: "Keypad") do |ui|
  ui.interactive(on_key_down: ->(event) { pressed.value = "Pressed: #{event.key}" },
                 on_key_up: ->(event) { pressed.value = "Released: #{event.key}" }) do |area|
    area.text(pressed.value)
  end
end
