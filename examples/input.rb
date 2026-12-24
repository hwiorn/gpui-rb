require "gpui"

name = GPUI.state("")
GPUI.run(title: "Greeting") do |ui|
  ui.input(name, placeholder: "Name")
  ui.text("Hello, #{name.value}")
end
