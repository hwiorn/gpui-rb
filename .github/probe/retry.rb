# Temporary: what happens after a failed load, and where the choices of a select are.
require "gpui"; require "json"; require_relative "../../test/windows_input"; require ENV["GPUI_NATIVE"]
r = {}; asked = []; web = nil; log = []; t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
now = -> { (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0).round(2) }
web = GPUI::WebView.new(on_navigate: ->(u) { asked << [now.call, u]; true })
steps = [
  [8, -> { web.load("http://127.0.0.1:9/") }], [0.1, -> { r["refused_port"] = [web.url, web.error, web.loading?] }],
  [4, -> { web.load("http://nothing.invalid/") }], [0.1, -> { r["unknown_host"] = [web.url, web.error, web.loading?] }],
  [1.5, -> { web.load_html('<body style="margin:0"><select id=s style="position:absolute;left:10px;top:90px;width:120px;height:30px"><option>one<option>two<option>three</select>') }],
  [2.5, -> { x, y = WindowsInput.origin("Retry"); WindowsInput.call("mousemove", x + 60, y + 105); WindowsInput.call("click", 1) }],
  [0, -> { GPUI.desktop.close }]
]
go = -> { w, s = steps.shift; s&.call; GPUI.tasks.after(w) { go.call } if steps.any? }
GPUI.run(title: "Retry", size: [420, 300], on_open: -> { GPUI.tasks.after(0.5) { go.call } }) do |ui|
  log << [now.call, web.error, web.loading?]
  ui.web_view(web, width: 420, height: 300)
end
puts JSON.generate(r.merge("asked" => asked, "log" => log))
