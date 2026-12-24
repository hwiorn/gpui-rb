# frozen_string_literal: true

require "gpui"

display = GPUI.state("0")
left = GPUI.state(0.0)
operator = GPUI.state("")
replace = GPUI.state(true)

# @type var press: ^(String) -> void
press = lambda do |key|
  case key
  when "C"
    display.value = "0"
    operator.value = ""
    replace.value = true
  when /\A[0-9.]\z/
    text = replace.value ? "0" : display.value
    next if text.size >= 12 || (key == "." && text.include?("."))

    display.value = text == "0" && key != "." ? key : text + key
    replace.value = false
  when "DEL"
    next if replace.value

    display.value = display.value.size > 1 ? display.value.chop : "0"
  when "+", "-", "*", "/", "="
    next if display.value == "Error"

    right = display.value.to_f
    unless replace.value || operator.value.empty?
      right = case operator.value
              when "+" then left.value + right
              when "-" then left.value - right
              when "*" then left.value * right
              else left.value / right
              end
    end
    display.value = right.finite? ? format("%.12g", right) : "Error"
    left.value = right
    operator.value = key == "=" || !right.finite? ? "" : key
    replace.value = true
  end
end

aliases = { "enter" => "=", "return" => "=", "escape" => "C", "c" => "C", "backspace" => "DEL", "," => "." }
# @type var keyboard: GPUI::key_handler
keyboard = lambda do |event|
  next if event.platform || event.control || event.alt

  key = event.key
  key = "+" if event.shift && key == "="
  key = "*" if event.shift && key == "8"
  press.call(aliases.fetch(key, key))
end

GPUI.run(title: "Calculator", size: [320, 412], resizable: false) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 16)) do |body|
    body.interactive(focus_key: :display, on_key_down: keyboard,
                     style: GPUI.style(background: "#F1F3F4", radius: 6, padding: 12)) do |readout|
      readout.text("Tab for keyboard   #{operator.value}", size: 11)
      readout.text(display.value, size: 24, weight: :bold, style: GPUI.style(text_align: :right))
    end
    body.grid(columns: 4, gap: 8) do |pad|
      %w[7 8 9 / 4 5 6 * 1 2 3 - C 0 = +].each do |key|
        cap = GPUI.style(text_align: :center, padding_y: 12)
        cap = cap.merge(GPUI.style(background: "#265FA8", color: "#FFFFFF", hover: "#193E71")) if key == "="
        pad.button(key, style: cap) { press.call(key) }
      end
    end
    body.row(gap: 8) do |tools|
      %w[. DEL].each do |key|
        tools.button(key, style: GPUI.style(grow: 1, text_align: :center)) { press.call(key) }
      end
    end
  end
end
