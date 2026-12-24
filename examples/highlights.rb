require "gpui"

source = GPUI.state("def greet\n  puts 'Hello'\nend")
GPUI.run(title: "Source") do |ui|
  ui.input(source, multiline: true, wrap: true, highlights: lambda do |text, inline|
    text.split(/(\b(?:def|end)\b)/).each do |part|
      next if part.empty?
      if part == "def" || part == "end"
        inline.span(part, color: "#8040b0", weight: :bold)
      else
        inline.span(part)
      end
    end
  end)
end
