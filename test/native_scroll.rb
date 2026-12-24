# frozen_string_literal: true

require "gpui"

# allium:GPUI/Viewport
handle = GPUI::ScrollHandle.new
handle.scroll_to_item(1)
session = GPUI::Session.new do |ui|
  ui.scroll(height: 70, handle:, restrict_scroll_to_axis: true) do |pane|
    pane.text("Overview")
    pane.text("Details")
  end
end
begin
  frame = session.snapshot
  GPUI.send(:native_validate, frame)
  [{ op: "item", index: 2 }, { op: "top", index: -1 }, { op: "bogus" }, { op: "anchor" },
   { op: "offset", x: -2, y: 0 }, { op: "offset", x: 0, y: 16_777_217 }].each do |command|
    root = JSON.parse(frame)
    root.dig("children", 0, "tracking")["command"] = command
    begin
      GPUI.send(:native_validate, JSON.generate(root))
      abort "invalid native scroll command accepted: #{command}"
    rescue ArgumentError
      next
    end
  end
  puts "native tracked scroll frame accepted; malformed commands rejected"
ensure
  session.close
end
