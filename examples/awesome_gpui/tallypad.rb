# frozen_string_literal: true

require "gpui"

notes = GPUI.state("cost = 3 * 40\ntax = cost * 15%\ncost + tax")
operand = /(?:[a-z]+|[+-]?\d+(?:\.\d+)?)%?/
expression = /\A(?:([a-z]+)\s*=\s*)?(#{operand})(?:\s*([-+*\/])\s*(#{operand}))?\z/

GPUI.run(title: "Calculation notes", size: [720, 500]) do |ui|
  ui.text("Calculation notes", size: 22, weight: :bold)
  ui.text("One operation per line: + - * /   |   Lowercase names and percentages are supported.")
  ui.row(gap: 16) do |panel|
    panel.input(notes, placeholder: "Expressions", multiline: true, line_numbers: true,
                visible_lines: 12, style: GPUI.style(width: 340))
    panel.scroll(height: 320) do |answers|
      # @type var variables: Hash[String, Float]
      variables = {}
      total = 0.0
      notes.value.lines.each_with_index do |line, index|
        next if line.strip.empty?

        prefix = "#{index + 1}: "
        match = expression.match(line.strip)
        unless match
          answers.text(prefix + "Invalid expression")
          next
        end
        name, first, operator, second = match.captures
        begin
          numbers = [first, second].compact.map do |token|
            key = token.delete_suffix("%")
            number = key.match?(/\A[a-z]/) ? variables.fetch(key) : Float(key)
            token.end_with?("%") ? number / 100.0 : number
          end
          left = numbers.fetch(0)
          right = numbers.fetch(1, 0.0)
          if operator == "/" && right.zero?
            answers.text(prefix + "Division by zero")
            next
          end
          result = case operator
                   when "+" then left + right
                   when "-" then left - right
                   when "*" then left * right
                   when "/" then left / right
                   else left
                   end
          unless result.finite?
            answers.text(prefix + "Out of range")
            next
          end
          variables[name] = result if name
          total += result
          answers.text(prefix + format("%.10g", result))
        rescue KeyError
          answers.text(prefix + "Unknown name")
        end
      end
      label = total.finite? ? format("%.10g", total) : "Out of range"
      answers.text("Total: #{label}", weight: :bold)
    end
  end
  ui.button("Clear") { notes.value = "" }
end
