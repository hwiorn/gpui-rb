# frozen_string_literal: true

# Opens a real window on macOS, Linux or Windows and talks only to a server on this computer.
unless ENV["GPUI_GUI_TESTS"] == "1"
  warn "Skipped: visible window tests require GPUI_GUI_TESTS=1"
  exit 0
end

require "gpui"
require "json"
require "socket"
require "timeout"

abort "macOS, Linux or Windows only" unless RUBY_PLATFORM.match?(/darwin|linux|mingw/)

if ARGV.first
  require ARGV.fetch(0)
  base = ARGV.fetch(1)
  seen = {}
  frames = true
  saved = "gpui-web-view-#{Process.pid}.bin"
  shown = GPUI.state(true)
  steps = []
  asked = []
  advance = lambda {
    warn "#{steps.length} steps left: #{seen.keys.last}" if ENV["GPUI_GUI_TRACE"]
    steps.shift&.call
  }
  web = nil
  web = GPUI::WebView.new(profile: ARGV.fetch(2), on_load: -> { seen["still_loading"] ||= web.loading?; advance.call },
                          on_navigate: ->(url) { asked << url
                            next frames if url.end_with?("/shared")
                            next true unless url.end_with?("/refused")

                            GPUI.tasks.after(0.2) { advance.call }
                            false
                          },
                          on_message: ->(value) { seen["message"] = value; advance.call })
  sid = GPUI::WebCookie.new(name: "sid", value: "s", domain: "127.0.0.1", http_only: true, expires: Time.now + 600)
  keep = ->(name) { ->(value, error) { seen[name] = error ? "error: #{error}" : value; advance.call } }
  steps.push(
    -> { web.evaluate("document.body.textContent", &keep.("first")) },
    -> { web.evaluate("[innerWidth, innerHeight]", &keep.("size")) },
    -> { web.evaluate("document.cookie", &keep.("script_cookies")) },
    -> { web.evaluate("missing()", &keep.("script_error")) },
    -> { web.cookies("#{base}/") { |list, error| keep.("jar").call(list.to_h { |c| [c.name, c.http_only] }, error) } },
    -> { web.evaluate("let deep = []; for (let i = 0; i < 110; i++) deep = [deep]; window.webkit.messageHandlers.gpui.postMessage(deep); 1", &keep.("deep_message")) },
    -> { web.evaluate("let nest = []; for (let i = 0; i < 110; i++) nest = [nest]; nest", &keep.("deep_result")) },
    -> { web.evaluate("window.webkit.messageHandlers.gpui.postMessage({a: [1, null]}); 1") },
    -> { web.evaluate("location.href = '/refused'; 1") },
    -> { web.evaluate("location.href = '/next'; 1") },
    -> { web.evaluate("location.pathname", &keep.("path")) },
    -> { web.back },
    -> { web.delete_cookie(sid) { |error| keep.("deleted").call(true, error) } },
    # What an inner frame may open says nothing about the page itself.
    lambda {
      web.evaluate("const f = document.createElement('iframe'); f.srcdoc = '<a href=/shared>x</a>'; " \
                   "f.onload = () => { f.onload = null; f.contentDocument.links[0].click() }; document.body.append(f); 1")
      GPUI.tasks.after(0.8) { advance.call }
    },
    lambda {
      frames = false
      web.evaluate("location.href = '/shared'; 1")
      GPUI.tasks.after(0.8) { advance.call }
    },
    -> { web.evaluate("location.pathname", &keep.("after_frame")) },
    lambda {
      web.evaluate("location.href = '/file/#{saved}'; 1")
      GPUI.tasks.after(0.8) { advance.call }
    },
    lambda {
      seen["files"] = ["", "Downloads"].count { |dir| File.exist?(File.join(Dir.home, dir, saved)) }
      web.evaluate("location.pathname", &keep.("after_file"))
    },
    -> { web.load("#{base}/first"); web.load(base.sub("http", "HTTP")) },
    -> { web.evaluate("document.body.textContent", &keep.("second")) },
    # The reason stays, and nobody asks on_navigate again for an address that failed.
    lambda {
      web.load(ARGV.fetch(3))
      GPUI.tasks.after(2.5) { seen["failed"] = [web.error.to_s.empty?, web.loading?]; advance.call }
    },
    -> { web.load_html("<title>Own</title><p>한글</p>") },
    -> { web.evaluate("document.body.textContent", &keep.("html")) },
    -> { web.clear_data { |error| keep.("cleared").call(true, error) } },
    -> { web.cookies { |list, error| keep.("empty").call(list.length, error) } },
    # Only WebView2 has a browser process for the pages of one program, which can end alone.
    lambda {
      next advance.call unless RUBY_PLATFORM.include?("mingw")

      find = "(Get-CimInstance Win32_Process -Filter \"ParentProcessId=#{$$} and Name='msedgewebview2.exe'\").ProcessId"
      IO.popen(["powershell", "-NoProfile", "-Command", find], &:read).split.each { |id| Process.kill("KILL", id.to_i) }
      GPUI.tasks.after(3) { seen["ended"] = [web.error, web.loading?]; web.load("#{base}/") }
    },
    -> { RUBY_PLATFORM.include?("mingw") ? web.evaluate("location.pathname", &keep.("after_end")) : advance.call },
    -> { shown.value = false; web.load("#{base}/last"); web.close; GPUI.tasks.after(0.5) { seen["closed"] = [web.url, web.loading?]; advance.call } },
    -> { GPUI.desktop.close }
  )
  GPUI.run(title: "Web view test", size: [500, 300], on_open: lambda {
    # An interrupted run leaves its cookies in the profile.
    web.clear_data { web.set_cookie(sid) { |error| seen["set"] = error; web.load("#{base}/") } }
  }) do |ui|
    ui.text("#{web.title} #{web.progress}")
    ui.web_view(web, width: 480, height: 240) if shown.value
  end
  puts JSON.generate(seen.merge("asked" => asked))
  exit
end

library = ENV.fetch("GPUI_NATIVE") { abort "set GPUI_NATIVE to the built extension" }
server = TCPServer.new("127.0.0.1", 0)
answer = lambda do |client|
  path = client.gets
  warn "request: #{path}" if ENV["GPUI_GUI_TRACE"]
  sent = ""
  while (line = client.gets) && line != "\r\n"
    sent = line.split(":", 2).last.strip if line.downcase.start_with?("cookie:")
  end
  kind = path.to_s.include?("/file/") ? "application/octet-stream\r\nContent-Disposition: attachment" : "text/html"
  client.write("HTTP/1.1 200 OK\r\nContent-Type: #{kind}\r\nSet-Cookie: srv=1; HttpOnly; Path=/; Max-Age=600\r\n" \
               "Content-Length: #{sent.bytesize}\r\nConnection: close\r\n\r\n#{sent}")
rescue SystemCallError
  # A newer load drops the connection of the one before it.
  nil
ensure
  client.close
end
# WebKit can hold a connection open before it sends anything, so never wait for one alone.
Thread.new { loop { Thread.new(server.accept, &answer) } }
base = "http://127.0.0.1:#{server.addr[1]}"
closed = TCPServer.open("127.0.0.1", 0) { |unused| unused.addr[1] }
pipe = IO.popen([RbConfig.ruby, "-Ilib", __FILE__, library, base, "org.gpui-rb.test.web", "http://127.0.0.1:#{closed}/"])
begin
  result = JSON.parse(Timeout.timeout(60) { pipe.read })
rescue Timeout::Error
  Process.kill("KILL", pipe.pid)
  abort "the web view did not finish"
end
pipe.close
abort "the window failed" unless $?.success?
expected = { "set" => nil, "first" => "sid=s", "size" => [480, 240], "script_cookies" => "", "jar" => { "sid" => true, "srv" => true },
             "message" => { "a" => [1, nil] }, "path" => "/next", "deleted" => true, "after_frame" => "/", "after_file" => "/", "files" => 0, "second" => "srv=1", "html" => "한글",
             "failed" => [false, false], "cleared" => true, "empty" => 0,
             "still_loading" => false, "closed" => [nil, false], "deep_message" => 1, "deep_result" => "error: the result is not a JSON value" }
expected.update("ended" => ["the browser process ended", false], "after_end" => "/") if RUBY_PLATFORM.include?("mingw")
expected.each { |name, value| abort "#{name}: #{result[name].inspect} instead of #{value.inspect}" unless result[name] == value }
abort "script error: #{result["script_error"]}" unless result["script_error"].to_s.include?("missing")
abort "asked: #{result["asked"]}" unless result["asked"].grep_v(%r{/shared|/file/}) == ["#{base}/refused", "#{base}/next", "#{base}/"]
puts "Web view: cookies, scripts, messages, navigation and storage verified"
