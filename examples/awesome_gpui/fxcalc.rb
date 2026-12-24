# frozen_string_literal: true

require "gpui"

rates = { "USD" => 1.0, "EUR" => 0.8, "JPY" => 150.0, "GBP" => 0.7 }
names = { "USD" => "Dollar", "EUR" => "Euro", "JPY" => "Yen", "GBP" => "Pound" }
base = GPUI.state("USD")
amount = GPUI.state("100")
filter = GPUI.state("")

GPUI.run(title: "Currency board", size: [560, 480]) do |ui|
  ui.text("Currency board", size: 22, weight: :bold)
  ui.text("Offline demo with fictional rates, not market quotes.")
  ui.row(gap: 24) do |panel|
    panel.column(gap: 8) do |entry|
      entry.text("Amount in #{base.value}", weight: :bold)
      entry.input(amount, placeholder: "Amount", style: GPUI.style(width: 180))
      %w[789 456 123 .0].each do |digits|
        entry.row(gap: 6) do |keys|
          digits.each_char do |digit|
            keys.button(digit, style: GPUI.style(width: 54)) do
              next if digit == "." && amount.value.include?(".")

              amount.value += digit if amount.value.size < 15
            end
          end
        end
      end
      entry.row(gap: 6) do |actions|
        actions.button("Backspace") { amount.value = amount.value.chop }
        actions.button("Clear") { amount.value = "" }
      end
    end
    panel.column(gap: 10) do |board|
      board.text("Choose a base currency", weight: :bold)
      board.input(filter, placeholder: "Filter currencies", style: GPUI.style(width: 260))
      value = amount.value
      if !value.match?(/\A(?:\d{1,12}(?:\.\d{0,8})?|\.\d{1,8})\z/) || value.to_f.zero?
        board.text("Enter a positive amount.")
        next
      end
      visible = rates.keys.select { |code| "#{code} #{names.fetch(code)}".downcase.include?(filter.value.strip.downcase) }
      board.text("No matching currencies.") if visible.empty?
      visible.each do |code|
        board.row(gap: 12) do |row|
          row.button("Use #{code}", disabled: base.value == code) { base.value = code }
          row.text(format("%s %.2f", code, value.to_f * rates.fetch(code) / rates.fetch(base.value)))
        end
      end
    end
  end
end
