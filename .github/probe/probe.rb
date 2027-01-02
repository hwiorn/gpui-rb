require "gpui"; require "json"; require "socket"; require_relative "../../test/windows_input"; require ENV["GPUI_NATIVE"]
server = TCPServer.new("127.0.0.1", 0); base = "http://127.0.0.1:#{server.addr[1]}"
Thread.new { loop { Thread.new(server.accept) { |c| path = c.gets.to_s.split[1]; nil while (l = c.gets) && l != "\r\n"
  code = path == "/missing" ? "404 Not Found" : "200 OK"; body = "<title>T#{path}</title>page #{path}"
  c.write "HTTP/1.1 #{code}\r\nContent-Type: text/html\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}"; c.close } } }
r = {}; asked = []; loads = 0; web = nil; steps = []; o = nil; field = GPUI.state(""); show = GPUI.state(true); low = GPUI.state(false)
T = ->(*a) { WindowsInput.call(*a) }
at = ->(x, y) { T.("mousemove", o[0] + x, o[1] + y) }
read = ->(n, s) { web.evaluate(s) { |v, e| r[n] = e ? "error: #{e}" : v } }
T0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
go = -> { w, s = steps.shift; warn "STEP #{steps.size} left at #{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - T0).round(1)}"; begin; s&.call; rescue => e; r["raised"] = e.full_message(highlight: false); end; GPUI.tasks.after(w) { go.call } if steps.any? }
PAGE = '<title></title><body style="margin:0;background:#dfe"><input id=i style="position:absolute;left:10px;top:10px;width:200px"><a id=w href="/new" target=_blank style="position:absolute;left:10px;top:60px">new window</a>'
web = GPUI::WebView.new(on_navigate: ->(u) { asked << u; !u.include?("refused") }, on_load: -> { loads += 1 })
steps = [
  [2, -> { web.load_html(PAGE, base_url: "#{base}/own#part") }],
  [0.5, -> { o = WindowsInput.origin("Probe"); r["status_html"] = [web.url, web.title, web.loading?, web.progress, web.error]; read.("origin", "location.href + ' ' + devicePixelRatio") }],
  [0.5, -> { at.(60, 15); T.("click", 1) }], [0.5, -> { T.("type", "one") }], [0.3, -> { r["field_1"] = field.value }],
  [0.5, -> { at.(60, 60); T.("click", 1) }], [0.5, -> { T.("type", "page") }], [0.5, -> { read.("page_1", "i.value + document.hasFocus()"); r["field_2"] = field.value }],
  [0.5, -> { at.(60, 15); T.("click", 1) }], [0.5, -> { T.("type", "two") }], [0.5, -> { read.("page_2", "i.value + document.hasFocus()"); r["field_3"] = field.value }],
  [0.5, -> { at.(60, 60); T.("click", 1) }], [0.5, -> { T.("key", "Tab", "Tab", "Tab") }], [0.5, -> { T.("type", "x"); read.("after_tab", "document.hasFocus() + ' ' + i.value"); }], [0.3, -> { r["field_4"] = field.value }],
  [1.5, -> { at.(40, 110); T.("click", 1) }], [0.3, -> { r["new_window"] = [web.url, web.title, web.can_go_back?, loads] }],
  [1.5, -> { web.load("#{base}/missing") }], [0.3, -> { r["404"] = [web.url, web.title, web.error, loads] }],
  [3, -> { web.load("http://127.0.0.1:1/") }], [0.3, -> { r["unreachable"] = [web.url, web.error, web.loading?, loads] }],
  [3, -> { web.load("http://nothing.invalid/") }], [0.3, -> { r["unknown_host"] = [web.url, web.error, web.loading?] }],
  [1, -> { web.load("#{base}/ok") }], [0.5, -> { web.evaluate("location.href='/refused'") }], [0.3, -> { r["refused"] = [web.url, web.loading?, web.error] }],
  [1, -> { web.evaluate("location.href='mailto:a@b.c'") }], [0.3, -> { r["mailto"] = [web.url, web.loading?, web.error]; read.("undefined", "undefined") }],
  [1, -> { web.load_html("x" * 1_048_576) }], [0.5, -> { read.("big", "document.body.textContent.length"); r["big_status"] = [web.url, web.title, web.error] }],
  [1, -> { web.load_html(PAGE, base_url: "#{base}/") }],
  [1.5, -> { low.value = true }], [1.5, -> { read.("clipped", "[innerWidth, innerHeight, document.visibilityState]") }],
  [1, -> { show.value = false }], [0.5, -> { read.("hidden", "document.visibilityState + 1") }], [1.5, -> { show.value = true; low.value = false }], [0.5, -> { read.("shown", "document.visibilityState") }],
  [1, -> { web.close; r["closed"] = [web.url, web.loading?] }], [0.5, -> { read.("after_close", "location.href") }],
  [1, -> { web.cookies("#{base}/") { |l, e| r["jar"] = e || l.size } }],
  [0, -> { GPUI.desktop.close }]
]
GPUI.run(title: "Probe", size: [420, 320], on_open: -> { GPUI.tasks.after(0.5) { go.call } }) do |ui|
  ui.input(field, placeholder: "field")
  ui.div(style: GPUI.style(height: low.value ? 90 : 260, overflow: :hidden)) { |d| d.web_view(web, width: 420, height: 260) } if show.value
  ui.text("below the page")
end
puts JSON.pretty_generate(r.merge("asked" => asked, "loads" => loads))
