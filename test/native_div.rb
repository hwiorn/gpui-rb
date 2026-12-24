# frozen_string_literal: true

require "gpui"

# allium:GPUI/ElementAudit
session = GPUI::Session.new do |ui|
  ui.div(group: "toolbar", display: :row, gap: 6) do |row|
    row.div(group_hover: "toolbar", tooltip: "Select", style: GPUI.style(hover: "#11ffee"),
            on_click: -> { raise "schema validation must not dispatch clicks" }) { |tile| tile.text("Select") }
    row.div(display: :column) { |d| d.button("Save") { raise "unexpected click" } }
  end
end
begin
  frame = session.snapshot
  GPUI.send(:native_validate, frame)
  GPUI.send(:native_validate_update, frame, session.update(nil))
  [{ display: "bogus" }, { display: "block", gap: 1 }, { gap: -1 }, { gap: 65_536 },
   { group: "" }, { group: "a" * 129 }, { group_hover: "toolbar" }, { tooltip: "a\0b", id: 1 },
   { tooltip: "a" * 4097, id: 1 }, { tooltip: "Missing id" }, { click: 0 }, { id: 0 },
   { children: [{ kind: "unknown" }] }].each do |change|
    root = JSON.parse(frame)
    root.fetch("children").first.merge!(change.transform_keys(&:to_s))
    begin
      GPUI.send(:native_validate, JSON.generate(root))
      abort "native div accepted invalid #{change.keys.inspect}"
    rescue ArgumentError
      next
    end
  end
  puts "native div layout, interactions and malformed frames checked"
ensure
  session.close
end
