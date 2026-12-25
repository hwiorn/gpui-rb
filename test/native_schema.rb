# frozen_string_literal: true
require "gpui"

commands = GPUI::Commands.new.register(:check, shortcut: "cmd-k") { raise "unexpected dispatch" }
GPUI.validate(size: [480, 320], commands:) do |ui|
  ui.center do |c|
    c.scroll(height: 180) do |s|
      s.grid(columns: 2) do |g|
        g.fade { |f| f.text("typed") }
        g.button("verify") { raise "unexpected click" }
      end
    end
  end
end
begin
  GPUI.send(:native_validate, '{"kind":"broken"}')
  abort "bad snapshot accepted"
rescue ArgumentError
  puts "native frame accepted; malformed frame rejected"
end
invalid = { kind: "text", content: "bad", size: 12, weight: "normal", style: {},
            window: { fullscreen: false, resizable: true } }
begin
  GPUI.send(:native_validate, JSON.generate(invalid))
  abort "non-root frame accepted"
rescue ArgumentError
  puts "non-root frame rejected"
end
count = 0
session = GPUI::Session.new do |ui|
  ui.text(count.to_s)
  ui.button("+") { count += 1 }
  ui.text("extra") if count > 1
end
frame = session.snapshot
GPUI.send(:native_validate_update, frame, session.update(0))
GPUI.send(:native_validate_update, frame, session.update(0))
begin
  invalid = JSON.generate(patch: [[42, JSON.parse(frame).fetch("children").first]])
  GPUI.send(:native_validate_update, frame, invalid)
  abort "invalid patch accepted"
rescue ArgumentError
  puts "native patch and replacement accepted; invalid index rejected"
end

commands.menu("File") { |menu| menu.item("Check", :check) }
value = GPUI.state("waiting")
on_drop = ->(item) { value.value = item }
session = GPUI::Session.new(commands:, on_open: -> { GPUI.tasks.after(0) { value.value = "active" } }) do |ui|
  ui.draggable("payload") { |source| source.text("Drag") }
  ui.drop_target(on_drop:) { |target| target.text(value.value) }
  ui.input(GPUI.state("one\ntwo"), multiline: true)
end
begin
  frame = session.snapshot
  GPUI.send(:native_validate, frame)
  session.start
  GPUI.send(:native_validate_update, frame, session.poll)
  abort "timer callback not dispatched" unless value.value == "active"
  source, target = JSON.parse(frame).fetch("children")
  GPUI.send(:native_validate_update, frame, session.transfer(source.fetch("id"), target.fetch("id")))
  abort "drop callback not dispatched" unless value.value == "payload"
  puts "native menu, editor, timer and drag frames accepted"
ensure
  session.close
end

GPUI.validate do |ui|
  ui.row(style: GPUI.style(align: :center, justify: :between, wrap: true)) do |row|
    row.text("Toolbar", style: GPUI.style(font: "Helvetica Neue", min_width: 80, grow: 1))
    row.choice("Mode", GPUI.state("A"), items: %w[A B])
    row.stepper("Copies", GPUI.state(3), min: 1, max: 10)
    row.progress("Ready", 0.5)
  end
  ui.canvas(width: 120, height: 60) do |pen|
    pen.polygon([[1, 2], [32, 48], [48, 12]], fill: "#e3e7eb")
    pen.polyline([[1, 2], [32, 48], [48, 12]], color: "#265fa8")
  end
end
puts "native adaptive style, forms and chart frames accepted"

GPUI.validate(theme: :dark) do |ui|
  ui.input(GPUI.state("Readable on white"))
  ui.input(GPUI.state("Custom\neditor"), multiline: true, style: GPUI.style(color: "#eeeeee", background: "#17191c"))
end
puts "dark theme editor style frames accepted"

GPUI.validate do |ui|
  ui.file_drop(on_drop: ->(_paths) { raise "unexpected file access" }) { |b| b.text("Files") }
end
puts "file drop frame accepted without opening a window"

actions = GPUI::Windows.new(app_id: "org.example.schema")
actions.window(on_open: lambda {
  api = GPUI.desktop
  api.copy("Draft")
  api.paste { raise "unexpected paste" }
  api.open_url("https://example.com/")
  api.reveal(".")
  api.choose_paths(directories: true, multiple: true) { raise "unexpected picker" }
  api.save_path(directory: ".", name: "test.txt") { raise "unexpected path" }
  api.prompt("OK?", buttons: %w[OK Cancel], level: :warning)
  api.activate
  api.title = "A"
  api.maximize
  api.minimize
  api.toggle_fullscreen
  api.system_notification("Ready", tag: "activity", actions: { "open" => "Open" })
  api.dismiss_notification("activity")
  api.close
}) { |ui| ui.text("schema only") }
actions.frames
actions.open(7, 0)
effects = actions.effects.map(&:last)
abort "missing commands" unless effects.size == 15
GPUI.send(:native_validate_commands, effects)
begin
  GPUI.send(:native_validate_commands, ['{"kind":"invalid"}'])
  abort "invalid command accepted"
rescue ArgumentError
  puts "desktop commands accepted without requesting OS services; unknown command rejected"
ensure
  actions.shutdown
end

GPUI.validate(on_resize: ->(_, _) { raise "unexpected resize" }) do |ui|
  ui.split(GPUI.state(220), height: 180) do |panes|
    panes.virtual_tree(GPUI::Tree.new(["Root"]) { raise "unexpected load" }, height: 100)
    panes.scroll(height: 110, axis: :both) do |body|
      body.button("Skip", disabled: true, tooltip: "Read-only") { raise "unexpected button" }
      body.rich_text { |line| line.span("Span 한글", italic: true, color: "#265fa8") }
      body.input(GPUI.state("한글\nline"), wrap: true, multiline: true,
                 highlights: ->(text, line) { line.span(text, weight: :bold) })
    end
  end
  ui.interactive(on_press: ->(_) { raise "unexpected pointer" }) do |surface|
    surface.text("Item", style: GPUI.style(left: -3, top: 3, opacity: 0.6, border: "#b8bec6", border_width: 2))
  end
end
puts "native resize, panes, virtual tree, rich editor, layers and input frames accepted"

GPUI.validate do |ui|
  options = GPUI::Picker.new(["Seoul", "Berlin"], selected: GPUI.state("Seoul"))
  rows = GPUI::TableModel.new(["Symbol", "Price"], count: 100_000) { raise "unexpected row read" }
  ui.picker("City", options) { raise "unexpected activation" }
  ui.slider("Level", GPUI.state(12), min: 0, max: 100, step: 5) { raise "unexpected change" }
  ui.virtual_table(rows, selected: GPUI.state(90), widths: [nil, 80], alignments: [:left, :right])
  ui.interactive(on_key_up: ->(_) { raise "unexpected key" }) { |area| area.text("Ready") }
end
puts "native keyboard surface, data columns, picker and slider frames accepted"

detail = GPUI::Session.new do |ui|
  ui.column(style: GPUI.style(padding_x: 12, text_align: :left)) do |col|
    col.text("Long label", style: GPUI.style(truncate: true, text_align: :right, max_width: 64))
    col.button("Open", style: GPUI.style(padding_y: 0, text_align: :center, truncate: false)) {}
  end
end
detail_frame = JSON.parse(detail.snapshot)
GPUI.send(:native_validate, JSON.generate(detail_frame))
{ "padding_x" => -1, "padding_y" => 65_536, "text_align" => "bad", "truncate" => 1 }.each do |key, value|
  broken = detail_frame.dup
  broken["style"] = { key => value }
  begin
    GPUI.send(:native_validate, JSON.generate(broken))
    abort "invalid native style accepted: #{key}"
  rescue ArgumentError
    # The bridge must reject invalid wire types even when Ruby validation is bypassed.
  end
end
puts "native detail style frame accepted; invalid style fields rejected"

grid_frame = JSON.parse(GPUI::Session.new do |ui|
  ui.virtual_table(GPUI::TableModel.new(["Name"], count: 1) { ["Ada"] }, show_header: false)
end.snapshot)
GPUI.send(:native_validate, JSON.generate(grid_frame))
grid_frame.fetch("children").first["show_header"] = "no"
begin
  GPUI.send(:native_validate, JSON.generate(grid_frame))
  abort "invalid native table header accepted"
rescue ArgumentError
  puts "native virtual table header flag validated"
end

# allium:GPUI/CanvasLabel
canvas_frame = JSON.parse(GPUI::Session.new do |ui|
  ui.canvas(width: 96, height: 40) do |pen|
    pen.text(1.5, -2, "한글 42", size: 12, color: "#265fa8")
  end
end.snapshot)
GPUI.send(:native_validate, JSON.generate(canvas_frame))
label = canvas_frame.dig("children", 0, "shapes", 0)
[["content", ""], ["content", "a\nb"], ["content", "a\u2028b"], ["content", "📈" * 1025],
 ["size", 0], ["size", 257], ["size", 1.5], ["color", 0x1000000], ["x", 16_777_217], ["y", -16_777_217]].each do |key, bad|
  original = label.fetch(key)
  begin
    label[key] = bad
    GPUI.send(:native_validate, JSON.generate(canvas_frame))
    abort "invalid canvas label #{key} accepted"
  rescue ArgumentError
    # Invalid wire values must be rejected before painting.
  ensure
    label[key] = original
  end
end
puts "native canvas label accepted; malformed label fields rejected"

# allium:GPUI/CanvasBorder
# allium:GPUI/CanvasUnderline
# allium:GPUI/CanvasSvg
marks_frame = JSON.parse(GPUI::Session.new do |ui|
  ui.canvas(width: 96, height: 40) do |pen|
    pen.rect(0, 0, 9, 9, border_width: 1, border_color: "#265fa8")
    pen.underline(0, 0, 9, color: "#265fa8")
    pen.svg(0, 0, 9, 9, '<svg viewBox="0 0 1 1"><rect width="1" height="1"/></svg>', color: "#265fa8", rotation: 5)
    pen.text(0, 0, "a", color: "#265fa8", decoration: :underline)
  end
end.snapshot)
GPUI.send(:native_validate, JSON.generate(marks_frame))
marks = marks_frame.dig("children", 0, "shapes")
[[marks[0]["border"], "widths", [1, 1, 1, -1]], [marks[0]["border"], "color", 0x1000000], [marks[0], "border", nil],
 [marks[1], "thickness", 0], [marks[1], "color", 0x1000000], [marks[1], "width", 16_777_217],
 [marks[2], "rotation", 361], [marks[2], "source", ""], [marks[2], "source", "x" * 262_145], [marks[2], "width", 0],
 [marks[3]["decoration"], "width", 0], [marks[3]["decoration"], "color", 0x1000000]].each do |shape, key, bad|
  original = shape[key]
  begin
    shape[key] = bad
    GPUI.send(:native_validate, JSON.generate(marks_frame))
    abort "invalid canvas #{key} #{bad.inspect[0, 20]} accepted"
  rescue ArgumentError
    # Invalid wire values must be rejected before painting.
  ensure
    original.nil? ? shape.delete(key) : shape[key] = original
  end
end
puts "native canvas marks accepted; malformed marks rejected"

require_relative "native_layers"
require_relative "native_paint"
require_relative "native_window_features"
require_relative "native_port_events"
require_relative "native_image_cache"
require_relative "native_sprite"
require_relative "native_pixel_surface"
require_relative "native_static_svg"
require_relative "native_interactive_text"
require_relative "native_transition"
require_relative "native_motion"
require_relative "native_div"
require_relative "native_scroll"
