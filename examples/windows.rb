require "gpui"

GPUI.windows do |app|
  app.window(title: "Main") { |ui| ui.text("Main window") }
  app.window(title: "Inspector", size: [360, 480]) { |ui| ui.text("Inspector") }
end
