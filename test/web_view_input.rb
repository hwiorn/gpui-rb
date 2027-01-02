# frozen_string_literal: true

# Drives a page with a real pointer and keyboard on X11 or Windows, so nobody else can use
# the display meanwhile. X11 needs xdotool, for example: xvfb-run ruby -Ilib test/web_view_input.rb
unless ENV["GPUI_GUI_TESTS"] == "1"
  warn "Skipped: visible window tests require GPUI_GUI_TESTS=1"
  exit 0
end

require "gpui"
require "json"

WINDOWS = RUBY_PLATFORM.include?("mingw")
abort "X11 or Windows only" unless WINDOWS || (RUBY_PLATFORM.include?("linux") && !ENV["DISPLAY"].to_s.empty?)
require_relative "windows_input" if WINDOWS
require ENV.fetch("GPUI_NATIVE") { abort "set GPUI_NATIVE to the built extension" }

PAGE = <<~HTML
  <body style="margin:0;height:900px;background:#eef">
  <textarea id=t style="position:absolute;left:10px;top:10px;width:300px;height:60px"></textarea>
  <select id=s style="position:absolute;left:10px;top:90px;width:120px;height:30px"><option>one<option>two<option>three</select>
  <button id=b style="position:absolute;left:150px;top:90px;width:100px;height:30px" onclick="log.push('click '+event.isTrusted)">Go</button>
  <a id=a href="/away" style="position:absolute;left:10px;top:140px">away</a>
  <p style="position:absolute;left:10px;top:160px;margin:0">some words to select in this line</p>
  <script>var log=[];t.addEventListener("keydown",e=>log.push(e.key+"/"+e.code+(e.ctrlKey?"/c":"")+(e.shiftKey?"/s":"")));
  b.addEventListener("dblclick",()=>log.push("double"))</script>
HTML

results = {}
typed = []
shown = GPUI.state(true)
asked = []
answers = { "confirm" => nil }
web = nil
steps = []
started = false
advance = lambda do
  pause, step = steps.shift
  step&.call
  # Hosted Windows runners take longer to deliver input.
  GPUI.tasks.after(WINDOWS ? pause * 2 : pause) { advance.call } if steps.any?
end
origin = nil
tool = lambda do |*words|
  next system("xdotool", *words.map(&:to_s), exception: true) unless WINDOWS
  # Windows opens its own windows at any time, and they would get the input instead.
  raise "another window took the input" unless %w[Input Info].any? { |title| WindowsInput.front?(title) }

  WindowsInput.call(*words)
end
tries = 0
locate = lambda do
  if WINDOWS
    origin = WindowsInput.origin("Input").then { |x, y| [x, y + 30] }
    next if WindowsInput.front?("Input")
    raise "another window keeps the keyboard" if (tries += 1) > 20

    # A click on the title bar brings the window forward once this step has returned.
    WindowsInput.call("mousemove", origin[0] + 100, origin[1] - 45)
    WindowsInput.call("click", 1)
    next steps.unshift([0.5, -> { locate.call }])
  end

  GPUI.desktop.window_info { |info| origin = [info.x, info.y + 30] }
end
move = ->(x, y) { tool.call("mousemove", origin[0] + x, origin[1] + y) }
click = ->(x, y) { move.call(x, y); tool.call("click", 1) }
read = ->(name, script) { web.evaluate(script) { |value, error| results[name] = error || value } }
web = GPUI::WebView.new(on_navigate: ->(url) { asked << url; false }, on_load: -> { GPUI.tasks.after(0.5) { advance.call } unless started; started = true })
tries_left = 20
accept = lambda do
  next click.call(210, 133) unless WINDOWS
  # The system draws this dialog, a while after the page asked.
  next tool.call("key", "Return") if WindowsInput.front?("Info")

  steps.unshift([0.3, -> { accept.call }]) if (tries_left -= 1).positive?
end
# Each step is followed by a pause for the page to react.
steps = [
  [0.4, -> { locate.call }],
  [0.4, -> { click.call(100, 40) }],
  [0.4, -> { tool.call("type", "Hi 1!") }],
  [0.4, -> { tool.call("key", "Return", "a", "b", "BackSpace", "Left", "F5", "Tab") }],
  [0.4, -> { read.call("typed", "t.value"); read.call("keys", "log.join(' ')") }],
  [0.4, -> { click.call(100, 40) }],
  [0.4, -> { tool.call("key", "--delay", 80, "ctrl+a", "ctrl+c") }],
  [0.4, -> { tool.call("key", "--delay", 80, "End", "ctrl+End", "ctrl+v") }],
  [0.4, -> { read.call("pasted", "t.value") }],
  [0.4, -> { click.call(60, 105) }],
  [0.4, -> { tool.call("key", "Down", "Return") }],
  [0.8, -> { read.call("menu_key", "s.value"); click.call(60, 105) }],
  [0.4, -> { click.call(60, 190) }],
  [0.4, -> { read.call("menu_pointer", "s.value"); web.evaluate("log = []; 1") }],
  [0.4, -> { move.call(200, 105); tool.call("click", "--repeat", 2, "--delay", 60, 1) }],
  [0.4, -> { read.call("clicks", "log.join(' ')"); click.call(20, 148) }],
  [0.2, -> { move.call(20, 170); tool.call("mousedown", 1) }],
  [0.2, -> { move.call(60, 172) }],
  [0.2, -> { move.call(200, 172) }],
  [0.4, -> { tool.call("mouseup", 1) }],
  [0.8, -> { read.call("selection", "String(getSelection()).trim()"); move.call(200, 200); tool.call("click", "--repeat", 3, 5) }],
  [0.4, -> { read.call("scrolled", "scrollY > 50") }],
  [0.8, -> { web.evaluate("scrollTo(0, 0); 1"); web.evaluate("confirm('Sure?')") { |value, _| answers["confirm"] = value } }],
  [0.8, -> { accept.call }],
  # WebView2 takes the keyboard from the window, which needs it back when the page goes away.
  *(WINDOWS ? [
    [0.4, -> { click.call(100, 40) }],
    [0.4, -> { shown.value = false }],
    [0.4, -> { typed.clear; tool.call("key", "a") }],
    [0.4, -> { results["hidden"] = typed.join; shown.value = true }],
    [0.4, -> { click.call(100, 40) }],
    [0.4, -> { shown.value = false; web.close }],
    [0.4, -> { typed.clear; tool.call("key", "b") }],
    [1.5, -> { results["closed"] = typed.join; shown.value = true }],
    [0.4, -> { locate.call; click.call(100, 40) }],
    [1.5, -> { WindowsInput.end_browsers }],
    [0.4, -> { typed.clear; tool.call("key", "c") }],
    [0, -> { results["ended"] = typed.join }]
  ] : []),
  [0, -> { system(*(ENV["GPUI_SHOT_TOOL"] || "import -window root").split, ENV["GPUI_SHOT"]) if ENV["GPUI_SHOT"]; GPUI.desktop.close }]
]
keystroke = ->(event) { typed << event.key if event.kind == :key_down }
GPUI.run(title: "Input", size: [420, 300], on_keystroke: keystroke, on_open: -> { web.load_html(PAGE, base_url: "http://localhost/") }) do |ui|
  ui.text("Title", style: GPUI.style(height: 30))
  ui.web_view(web, width: 420, height: 260) if shown.value
end

text = "Hi 1!\na"
expected = { "typed" => text, "menu_key" => "two", "menu_pointer" => "three", "clicks" => "click true click true double",
             "scrolled" => true }
expected.update("hidden" => "a", "closed" => "b", "ended" => "c") if WINDOWS
puts JSON.pretty_generate(results.merge(answers, "asked" => asked)) if ENV["GPUI_GUI_TRACE"]
expected.each { |name, value| abort "#{name}: #{results[name].inspect} instead of #{value.inspect}" unless results[name] == value }
abort "keys: #{results["keys"]}" unless %w[H/KeyH/s i/KeyI 1/Digit1 !/Digit1/s Enter/Enter Backspace/Backspace ArrowLeft/ArrowLeft F5/F5 Tab/Tab].all? { |key| results["keys"].split.include?(key) }
abort "pasted: #{results["pasted"]}" unless results["pasted"] == text * 2
abort "selection: #{results["selection"]}" unless results["selection"].to_s.include?("words to select")
abort "asked: #{asked}" unless asked == ["http://localhost/away"]
abort "confirm: #{answers}" unless answers["confirm"] == true
puts "Web view input: keys, clipboard, menus, clicks, selection, scrolling and dialogs verified"
