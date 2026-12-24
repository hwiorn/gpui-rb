# frozen_string_literal: true

require "gpui"

display = GPUI.state("0")
left = GPUI.state("0")
op = GPUI.state("")
fresh = GPUI.state(true)
# @type var history: Array[String]
history = []

# @type var press: ^(String) -> void
press = lambda do |key|
  if key == "AC" || display.value == "Error"
    display.value = left.value = "0"
    op.value = ""
    fresh.value = true
    next unless key.match?(/\A[0-9.]\z/)
  end

  case key
  when /\A[0-9.]\z/
    text = fresh.value ? "0" : display.value
    next if text.length >= 12 || (key == "." && text.include?("."))

    display.value = text == "0" && key != "." ? key : text + key
    fresh.value = false
  when "DEL"
    next if fresh.value

    text = display.value.chop
    display.value = text.empty? || text == "-" ? "0" : text
  when "%"
    display.value = format("%.10g", display.value.to_f / 100)
    fresh.value = op.value.empty?
  when "±"
    next if display.value.to_f.zero?

    display.value = display.value.start_with?("-") ? display.value.delete_prefix("-") : "-#{display.value}"
    fresh.value = false
  when "+", "−", "×", "÷", "="
    unless op.value.empty? || fresh.value
      a = left.value.to_f
      b = display.value.to_f
      result = case op.value
               when "+" then a + b
               when "−" then a - b
               when "×" then a * b
               else a / b
               end
      unless result.finite?
        display.value = "Error"
        op.value = ""
        fresh.value = true
        next
      end

      answer = result.zero? ? "0" : format("%.10g", result)
      if key == "="
        history.unshift("#{left.value} #{op.value} #{display.value} = #{answer}")
        history.pop if history.size > 2
      end
      display.value = answer
    end
    left.value = display.value
    op.value = key == "=" ? "" : key
    fresh.value = true
  end
end

commands = GPUI::Commands.new
commands.register(:clear, shortcut: "cmd-k") { press.call("AC") }
commands.register(:clear_pc, shortcut: "ctrl-k") { press.call("AC") }
keys = { "escape" => "AC", "backspace" => "DEL", "delete" => "DEL", "enter" => "=",
         "return" => "=", "/" => "÷", "*" => "×", "-" => "−", "," => "." }
# @type var keyboard: GPUI::key_handler
keyboard = lambda do |event|
  next if event.platform || event.control || event.alt

  key = event.key
  key = "+" if event.shift && key == "="
  key = "*" if event.shift && key == "8"
  key = "%" if event.shift && key == "5"
  press.call(keys.fetch(key, key))
end

ink = "#20333A"
casing = "#344C54"
ivory = "#F5EACF"
ember = "#FF9255"
lcd = "#BCD29A"
theme = GPUI::Theme.new(background: "#192E35", color: ivory)

GPUI.run(title: "Orbit 12", size: [380, 630], theme: theme, resizable: false, commands: commands) do |ui|
  ui.center do |desk|
    desk.column(gap: 14, style: GPUI.style(width: 348, background: casing, radius: 18, padding: 18)) do |body|
      body.row(style: GPUI.style(justify: :between, align: :center)) do |brand|
        brand.text("ORBIT   /   12", size: 18, weight: :bold)
        brand.text("POCKET CALC", size: 11, weight: :bold, style: GPUI.style(color: ember))
      end
      body.interactive(focus_key: :display, on_key_down: keyboard,
                       style: GPUI.style(background: lcd, color: ink, border: ink, border_width: 3, radius: 8, padding: 10)) do |screen|
        screen.row(style: GPUI.style(justify: :between)) do |status|
          status.text("TAB FOR KEYS", size: 10, weight: :bold)
          status.text(display.value == "Error" ? "AC OR DIGIT TO RESET" : (op.value.empty? ? "READY" : "#{left.value} #{op.value}"), size: 11)
        end
        screen.row(style: GPUI.style(justify: :end)) do |line|
          line.text(display.value, size: display.value.length > 12 ? 26 : 32, weight: :bold)
        end
      end
      body.grid(columns: 4, gap: 8) do |pad|
        %w[AC DEL ± ÷ 7 8 9 × 4 5 6 − 1 2 3 + 0 . % =].each do |key|
          color = case key
                  when "AC", "=" then ember
                  when /\A[0-9.]\z/ then ivory
                  else "#A5C9C7"
                  end
          face = GPUI.style(background: color, color: ink, hover: "#FFFFFF", border: ink, border_width: 2,
                            radius: 9, height: 46, text_align: :center, padding_y: 9)
          pad.button(key, style: face, appearance: ->(cap) { cap.text(key, size: 17, weight: :bold, style: GPUI.style(text_align: :center)) }) { press.call(key) }
        end
      end
      body.column(gap: 5) do |tape|
        tape.text("TAPE   /   SELECT TO RECALL", size: 11, weight: :bold)
        2.times do |index|
          entry = history[index]
          strip = GPUI.style(background: ink, color: ivory, hover: "#486772", height: 31, padding: 5)
          if entry
            tape.button(entry, style: strip, appearance: ->(line) { line.text(entry, size: 11) }) do
              press.call("AC")
              display.value = entry.split.last || "0"
            end
          else
            tape.text("—", style: strip)
          end
        end
      end
    end
  end
end
