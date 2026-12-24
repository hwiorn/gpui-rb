# frozen_string_literal: true

require "gpui"

session = GPUI::Session.new do |ui|
  ui.button("Go", tab_index: 8, tab_stop: false, active: "#ffeecc", focus_visible: "#11aabb",
            on_hover: ->(_entered) {}) {}
  ui.text("Wrapped", style: GPUI.style(line_clamp: 2, truncate: true, overflow: :hidden,
                                       decoration: :strikethrough))
  ui.interactive(on_release_out: ->(_event) {}, on_pressure: ->(_event) {}) { |child| child.text("Press") }
end
begin
  frame = session.snapshot
  GPUI.send(:native_validate, frame)
  [
    [0, "tab_index", -1], [0, "tab_index", 65_536], [0, "tab_stop", 0],
    [0, "hover_id", -1], [0, "active", true], [0, "focus_visible", "#11aabb"],
    [1, "line_clamp", 0], [1, "line_clamp", 65_536], [1, "decoration", "overline"],
    [1, "overflow", "drop"], [2, "events", ["squeeze"]]
  ].each do |index, key, bad|
    tree = JSON.parse(frame)
    node = tree.fetch("children").fetch(index)
    node = node.fetch("style") if index == 1
    node[key] = bad
    begin
      GPUI.send(:native_validate, JSON.generate(tree))
      abort "malformed event/style accepted: #{key} #{bad.inspect}"
    rescue ArgumentError
      next
    end
  end
  puts "native focus, hover, pressure and text styles accepted; 11 malformed fields rejected"
ensure
  session.close
end
