# Temporary: does the page have the keyboard after its window was inactive?
require "gpui"; require "json"; require_relative "../../test/windows_input"; require ENV["GPUI_NATIVE"]
if ARGV.first == "other"
  GPUI.run(title: "Other", size: [200, 150]) { |ui| ui.text("other") }
  exit
end
module Place
  extend Fiddle::Importer
  dlload "user32.dll"
  extern "int SetWindowPos(void*, void*, int, int, int, int, unsigned int)"
  extern "void* FindWindowW(void*, void*)"
  extern "void* GetForegroundWindow()"
end
T = ->(*a) { WindowsInput.call(*a) }
find = ->(title) { Place.FindWindowW(nil, "#{title}\0".encode("UTF-16LE")) }
pid = spawn(RbConfig.ruby, "-Ilib", __FILE__, "other"); sleep 4
Place.SetWindowPos(find.("Other"), nil, 20, 450, 0, 0, 0x15)
r = { click: [], title: [], gpui: [] }; web = nil; o = other = nil; steps = []; field = GPUI.state("")
web = GPUI::WebView.new
value = ->(list) { web.evaluate("[t.value, document.hasFocus(), document.activeElement.id]") { |v, e| r[list] << (e || v); web.evaluate("t.value = ''; 1") } }
away = -> { T.("mousemove", other[0] + 60, other[1] + 60); T.("click", 1) }
steps << [0.5, -> { Place.SetWindowPos(find.("Focus"), nil, 400, 60, 0, 0, 0x15) }]
steps << [0.3, -> { o = WindowsInput.origin("Focus"); other = WindowsInput.origin("Other") }]
8.times do |i|
  wait = [0.05, 0.3][i % 2]
  steps << [0.5, away] << [wait, -> { T.("mousemove", o[0] + 100, o[1] + 70); T.("click", 1) }] << [0.4, -> { T.("type", "abc") }] << [0.2, -> { value.(:click) }]
  steps << [0.5, away] << [wait, -> { T.("mousemove", o[0] + 100, o[1] - 15); T.("click", 1) }] << [0.4, -> { T.("type", "abc") }] << [0.2, -> { value.(:title) }]
end
steps << [0.5, -> { T.("mousemove", o[0] + 60, o[1] + 15); T.("click", 1) }]
4.times { steps << [0.5, away] << [0.3, -> { T.("mousemove", o[0] + 100, o[1] - 15); T.("click", 1) }] << [0.4, -> { T.("type", "x") }] << [0.2, -> { r[:gpui] << field.value }] }
steps << [0, -> { GPUI.desktop.close }]
go = -> { w, s = steps.shift; s&.call; GPUI.tasks.after(w) { go.call } if steps.any? }
GPUI.run(title: "Focus", size: [420, 300], on_open: -> { web.load_html('<body style="margin:0"><textarea id=t style="position:absolute;left:10px;top:10px;width:300px;height:80px"></textarea>'); GPUI.tasks.after(2) { go.call } }) do |ui|
  ui.input(field, placeholder: "field")
  ui.web_view(web, width: 420, height: 250)
end
Process.kill("KILL", pid)
puts JSON.pretty_generate(r)
