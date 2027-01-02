# frozen_string_literal: true

# Load only after native_validate has been bound. The platform event loop must stay closed.
require "gpui"

features = GPUI::WindowFeatures.new(kind: :popup, display: 0, min_size: [200, 100], movable: false,
                                    anchor: :bottom_right, offset: [-12, -12], background: :transparent)
frame = GPUI::Session.new(size: [300, 160], features:) do |ui|
  ui.native_view(:web, "Only text <article>", width: 280, height: 100)
  ui.native_view(:text, "Editable", width: 280, height: 40)
end.snapshot
GPUI.send(:native_validate, frame)

# allium:GPUI/WebPage
web = GPUI::WebView.new("https://example.com/", profile: "org.example")
page = GPUI::Session.new { |ui| ui.web_view(web, width: 200) }.snapshot
GPUI.send(:native_validate, page)
[->(node) { node["source"]["url"] = "file:///etc/passwd" }, ->(node) { node["source"]["html"] = "both" },
 ->(node) { node["source"]["revision"] = 0 }, ->(node) { node["id"] = 0 }, ->(node) { node["width"] = 0 },
 ->(node) { node["config"]["policy"] = 1 }].each_with_index do |change, index|
  broken = JSON.parse(page)
  change.call(broken.fetch("children").fetch(0))
  begin
    GPUI.send(:native_validate, JSON.generate(broken))
  rescue ArgumentError
    next
  end
  abort "invalid web view accepted: #{index}"
end
cookie = { name: "a", value: "b", domain: "c.com", path: "/", expires: nil, secure: false, http_only: true, same_site: "lax" }
config = { policy: false, messages: false }
GPUI.send(:native_validate_commands, [{ kind: "web_load", page: 1, config:, source: { revision: 1, html: "x" } }, { kind: "web_action", page: 1, action: "back" }, { kind: "web_cookies", ticket: 1, page: 1, config: },
                                      { kind: "web_set_cookie", ticket: 1, page: 1, config:, cookie: },
                                      { kind: "web_delete_cookie", ticket: 1, page: 1, config:, cookie: },
                                      { kind: "web_clear_data", ticket: 1, page: 1, config: },
                                      { kind: "web_script", ticket: 1, page: 1, config:, script: "1" }].map { |c| JSON.generate(c) })

# allium:GPUI/LayerShellPlacement
# allium:GPUI/WindowIcon
shell = { layer: :top, edges: %i[top left right], margin: [4, 8, 0, 8], reserve: 32, reserve_edge: :top, keyboard: :exclusive, namespace: "bar" }
strip = JSON.parse(GPUI::Session.new(size: [300, 32], features: GPUI::WindowFeatures.new(kind: :layer_shell, layer_shell: shell,
                                                                                         icon: "P6 1 1 255\n\xFF\x00\x00".b)) { |ui| ui.text("Bar") }.snapshot)
GPUI.send(:native_validate, JSON.generate(strip))
[["layer", "middle"], ["edges", ["center"]], ["margin", [1, 2]], ["keyboard", "always"], ["reserve", -2], ["reserve_edge", "bottom"], ["colour", 1]].each do |key, bad|
  broken = JSON.parse(JSON.generate(strip))
  broken["window"]["features"]["layer_shell"][key] = bad
  GPUI.send(:native_validate, JSON.generate(broken))
  abort "invalid layer_shell #{key} accepted"
rescue ArgumentError
  next
end

hidden = GPUI::Session.new(size: [250, 180], features: GPUI::WindowFeatures.new(show: false)) do |ui|
  ui.text("Reveal after three seconds")
end.snapshot
GPUI.send(:native_validate, hidden)
original = JSON.parse(hidden)
original.dig("window", "features").delete("show")
GPUI.send(:native_validate, JSON.generate(original))

commands = [{ kind: "resize", width: 1, height: 65_535 }, { kind: "hide_application" }]
GPUI.send(:native_validate_commands, commands.map { |command| JSON.generate(command) })
[[0, 1], [-1, 2], [1, 65_536], [nil, 2], [2.0, 1], [1, "1"]].each do |width, height|
  GPUI.send(:native_validate_commands, [JSON.generate(kind: "resize", width:, height:)])
  abort "native command accepts invalid dimensions: #{[width, height].inspect}"
rescue ArgumentError
  next
end

checks = [
  ->(data) { data.fetch("window").delete("size") },
  ->(data) { data.dig("window", "features")["kind"] = "typo" },
  ->(data) { data.dig("window", "features")["show"] = false },
  ->(data) { data.dig("window", "features")["show"] = 0 },
  ->(data) { data.dig("window", "features").merge!("kind" => "normal", "focus" => false, "show" => false) },
  ->(data) { data.dig("window", "features")["display"] = -1 },
  ->(data) { data.dig("window", "features")["position"] = [0, 0] },
  ->(data) { data.dig("window", "features")["offset"] = [16_777_217, 0] },
  ->(data) { data.dig("window", "features")["min_size"] = [0, 1] },
  ->(data) { data.dig("children", 0)["id"] = 0 },
  ->(data) { data.dig("children", 0)["content_type"] = "link" },
  ->(data) { data.dig("children", 0)["content"] = "x" * 65_537 },
  ->(data) { data.dig("children", 0)["content"] = "nul\0" },
  ->(data) { data.dig("children", 1)["height"] = 0 },
  ->(data) { data.dig("children", 1)["width"] = 65_536 }
]
checks.each_with_index do |change, index|
  malformed = JSON.parse(frame)
  change.call(malformed)
  begin
    GPUI.send(:native_validate, JSON.generate(malformed))
  rescue ArgumentError
    next
  end
  raise "native window/embedded validator accepted corruption #{index}"
end
puts "Native window features and embedded content: valid frame accepted; #{checks.length} invalid frames rejected"
