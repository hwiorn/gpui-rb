require "open3"
require "tempfile"
require "tmpdir"

# Keep deliberately broken code outside both the gem and normal Steep targets.
# Put the temporary Steepfile beside the original so signature paths stay valid.
Dir.mktmpdir("diagnostics-", ".") do |dir|
  path = File.join(dir, "invalid.rb")
  File.write(path, <<~RUBY)
    count = GPUI.state(0)
    count.value = "bad"
    GPUI.build do |ui|
      ui.column(gap: "8") {}
      ui.text("x", weight: :huge)
      ui.text("x", wieght: :bold)
      ui.button("no action")
      ui.buton("typo") {}
      ui.input(count)
      ui.button("x", style: "red") {}
      ui.component("invalid")
      ui.text("x", style: GPUI.style(radius: "1"))
      ui.canvas(width: 12, height: 12) { |pen| pen.circle(1, 2, 3, fill: 42) }
      ui.checkbox("wrong", count)
      ui.tabs(["one"], GPUI.state("first"))
    end
    GPUI::Commands.new.register(:save, shortcut: 5) {}
    GPUI::Commands.new.register(:save, shortcut: "cmd-s")
    GPUI::Commands.new.dispatch("wrong")
    GPUI::Builder.new
    GPUI::State.new(1).value = "wrong"
    GPUI::Computed.new
    GPUI::Style.new(radius: "wrong")
    GPUI::Drawing.new
    style = GPUI::Style.new(radius: 4)
    GPUI::Builder.new(style).text("ok")
    GPUI::State.new(1).value = 2
    GPUI::Computed.new { 1 }.value + 1
    GPUI::Drawing.new(100, 100).rect(0, 1, 2, 3, fill: "#000000")
    GPUI.style(justify: :sideways)
    GPUI.style(wrap: 3)
    GPUI.tasks.after("tomorrow") {}
    GPUI.tasks.async { 42 }.on_success { |value| value.upcase }
    GPUI::Commands.new.menu(:not_a_string) {}
    GPUI.build do |ui|
      ui.choice("Size", count, items: ["M"])
      ui.stepper("Count", count, min: 1, max: "many")
      ui.progress("Done", "0.75")
      ui.draggable(123) {}
      ui.drop_target(on_drop: "bad") {}
      ui.canvas(width: 10, height: 10) do |pen|
        pen.polyline([[1, "two"]], color: "#000000")
        pen.polygon([[1, 2]], fill: 42)
      end
    end
    GPUI.desktop.choose_paths(multiple: 1) {}
    GPUI.desktop.save_path(name: "test") {}
    GPUI.desktop.prompt("Retry?", level: :debug)
    GPUI.desktop.notify("Done", duration: "soon")
    GPUI.desktop.paste
    GPUI.build do |ui|
      ui.input(GPUI.state(""), read_only: 1)
      ui.input(GPUI.state(""), on_change: 3)
      ui.button("No", disabled: :yes) {}
      ui.video("clip.mp4", playing: 1)
      ui.rich_text { |run| run.span("hi", italic: :yes) }
      ui.file_drop(on_drop: "wrong") {}
      model = GPUI::TableModel.new(["x"], count: 1) { ["x"] }
      ui.virtual_table(model, selected: GPUI.state("bad"))
      ui.virtual_table(model) { |index| index.upcase }
      ui.button("face") {}.appearance&.children
    end
    GPUI.desktop.choose_paths { |paths| paths&.each { |path| path.upcase } }
    GPUI.state(0, key: 3)
    GPUI.run(app_id: true) {}
    GPUI.desktop.system_notification("Update", tag: 3)
    GPUI.desktop.dismiss_notification(3)
    GPUI.build do |ui|
      ui.interactive(on_press: false) {}
      ui.split(GPUI.state("50")) {}
      ui.scroll(height: 40, axis: :diagonal) {}
      ui.input(GPUI.state(""), highlights: :ruby)
    end
    GPUI.style(opacity: "half")
    GPUI.style(left: 3.5)
    GPUI.style(border_width: :thin)
    GPUI.run(on_resize: false) {}
    GPUI.tasks.animate(count, to: "end", duration: 1)
    GPUI.tasks.animate(count, to: 1, duration: 1, easing: :unknown)
    GPUI.build { |ui| ui.virtual_tree(count) }
    items = ["First", "Second"]
    picker = GPUI::Picker.new(items, selected: GPUI.state("First"))
    GPUI::Picker.new(items, selected: count)
    GPUI::Picker.new([1], selected: GPUI.state("First"))
    GPUI.build do |ui|
      ui.column do |panel|
        model = GPUI::TableModel.new(["x"], count: 1) { ["x"] }
        panel.virtual_table(model, alignments: [:decimal])
        panel.virtual_table(model, widths: ["auto"])
        panel.virtual_table(model, show_header: :no)
        panel.interactive(on_key_down: :press) {}
        panel.interactive(on_key_down: ->(event) { event.delta_x }) {}
        panel.slider("Level", GPUI.state("5"), min: 0, max: 10)
        panel.slider("Level", count, min: 0, max: "10")
        panel.picker("Item", count)
        panel.picker("Item", picker) { |chosen| chosen.odd? }
        panel.slider("Level", count, min: 0, max: 10) { |value| value.odd? }
        panel.picker(items.first || "Item", picker) { |chosen| chosen.upcase }
        panel.virtual_table(model, widths: [nil], alignments: [:center])
        panel.interactive(on_key_down: ->(event) { event.key.upcase }) {}
        panel.slider("Level", count, min: 0, max: 10, focus_key: false)
        panel.virtual_table(model, focus_key: [])
        panel.interactive(focus_key: 1.5, on_key_down: ->(event) { event.key }) {}
        panel.slider("Level", count, min: 0, max: 10, focus_key: :volume)
        panel.virtual_table(model, focus_key: 123)
        panel.interactive(focus_key: "canvas", on_key_down: ->(event) { event.key }) {}
      end
    end
    require "gpui/testing"
    grid = GPUI::DataGrid.new(["Key"], rows: [["a"]])
    nav = GPUI::Navigation.new(:home, routes: [:home, :detail])
    doc = GPUI::Document.new(name: "example", text: "Hello")
    driver = GPUI::Testing::Driver.new { |ui| ui.text("Ready") }
    driver.refresh.text?("Ready")
    GPUI.style(padding_x: 1.5)
    GPUI.style(padding_y: :auto)
    GPUI.style(text_align: :diagonal)
    GPUI.style(truncate: 1)
    nav.push("detail")
    grid.sort_by(0, direction: :random)
    grid.update([false])
    doc.find(3)
    driver.press(:save)
    driver.select_row("zero")
    GPUI.build do |ui|
      ui.data_grid(grid) { |row| row.join(",") }
      ui.input(doc, multiline: true, line_numbers: true, visible_lines: 8)
      ui.data_grid(grid, alignments: [:sideways])
      ui.input(doc, visible_lines: "8")
      ui.input(doc, line_numbers: 1)
      ui.line_plot([1, "two"], width: 100, height: 50)
      ui.candlestick_plot([[1, 2, 3]], width: 100, height: 50)
      ui.line_plot([1, 2], width: 100, height: 50, cursor: :end)
      ui.candlestick_plot([[1, 2, 1, 1]], width: 100, height: 50, cursor_color: 3)
    end
    GPUI::Document.import(path: 1)
    doc.export_copy(path: false)
    GPUI::Testing::Driver.load(:file)
    driver.command("save")
    driver.press("Save", occurrence: :all)
    GPUI::Viewport.new("800", 600)
    GPUI.build { |ui| ui.viewport(GPUI::Viewport.new(800, 600), min_width: false) {} }
    GPUI.build { |ui| ui.viewport(GPUI::Viewport.new(800, 600)) { |body, w, h| h.upcase } }
    GPUI::Form.new(name: false)
    GPUI::Form.new(name: "")["name"]
    GPUI::Form.new(name: "").load(name: 1)
    GPUI::Form.new(name: "").submit { |values| values.fetch(:name).odd? }
    GPUI::Field.new.required(false)
    GPUI::Field.new.validate { |value| value.empty? }
    GPUI.build { |ui| ui.field("Name", GPUI.state("")) }
    GPUI.build { |ui| ui.field("Name", GPUI::Field.new, hint: 1) }
    GPUI::History.new("x", limit: "10")
    GPUI::History.new("x").commit(3)
    GPUI::History.new("x").commit("y", revision: "1")
    GPUI::JsonStore.new("items.json", format: :items)
    GPUI::JsonStore.new("items.json", format: "items").write({ "bad" => Object.new })
    driver.drag("card", to: 1)
    driver.drag(0, to: :done)
    driver.reply(:prompt, "yes")
    driver.reply(:choose_paths, "not an array")
    driver.reply(:save_path, ["file"])
    driver.reply(:unknown, nil)
    GPUI::Calendar.new("2028-02-29", min: 1)
    GPUI::Calendar.new("2028-02-29").move("1")
    GPUI::Calendar.new("2028-02-29").select(false)
    GPUI.build { |ui| ui.date_picker("2028-02-29") }
    GPUI.build { |ui| ui.date_picker(GPUI::Calendar.new("2028-02-29")) { |day| day.odd? } }
    GPUI::ChartViewport.new(count: "100")
    GPUI::ChartViewport.new(count: 60).zoom(2.5)
    GPUI::ChartViewport.new(count: 60).pan(false)
    GPUI::ChartViewport.new(count: 60).seek("last")
    grid.apply(insert: [[false]])
    grid.apply(update: ["a"])
    grid.apply(delete: [nil])
    grid.apply(revision: "1")
    doc.find_previous("x")
    doc.go_to(line: "2")
    doc.go_to(line: 1, column: :last)
    driver.pointer(:click, x: 1, y: 1)
    driver.pointer(:press, x: "1", y: 1)
    driver.pointer(:move, x: 0, y: 0, button: :up)
    driver.key(:key_down, "a", repeat: 1)
    driver.key(:key_up, :left)
    GPUI.build { |ui| ui.canvas(width: 30, height: 30) { |pen| pen.text(0, 0, 7, color: "#000000") } }
    GPUI.build { |ui| ui.canvas(width: 30, height: 30) { |pen| pen.text(0, 0, "X", size: "14", color: "#000000") } }
    GPUI.build { |ui| ui.date_picker(GPUI::Calendar.new("2028-01-01"), day_style: ->(day) { :red }) }
    GPUI.build { |ui| ui.date_picker(GPUI::Calendar.new("2028-01-01"), day_style: ->(day) { day.date.odd?; nil }) }
    GPUI.style(line_clamp: "two")
    GPUI.style(decoration: :blink)
    GPUI.style(overflow: :scroll)
    GPUI.run(features: :floating) {}
    GPUI::WindowFeatures.new(anchor: :lower)
    GPUI::WindowFeatures.new(movable: 2)
    GPUI::GalleryCache.new(capacity: "three")
    GPUI::Accessibility.switch(:on)
    GPUI.build { |ui| ui.button("Bad", tab_stop: 1) {} }
    GPUI.build { |ui| ui.button("Bad", tab_index: "x") {} }
    GPUI.build { |ui| ui.button("Bad", a11y: "button") {} }
    GPUI.build { |ui| ui.button("Bad", on_hover: 1) {} }
    GPUI.build { |ui| ui.interactive(on_pressure: ->(event) { event.pressure.odd? }) {} }
    GPUI.build { |ui| ui.tab_group("group") {} }
    GPUI.build { |ui| ui.anchored(x: 1, y: 1, anchor: :middle) {} }
    GPUI.build { |ui| ui.deferred(priority: "last") {} }
    GPUI.build { |ui| ui.container_query { |box, width, height| box.text(width) } }
    GPUI.build { |ui| ui.list(count: "one") {} }
    GPUI.build { |ui| ui.uniform_list(count: 4, row_height: 2.5) {} }
    GPUI.build { |ui| ui.image_cache(:cache, generation: :current) {} }
    GPUI.build { |ui| ui.gif(12) }
    GPUI.build { |ui| ui.sprite("not an asset", color: "#ffffff", motion: :rotate, period_ms: 500) }
    GPUI.build { |ui| ui.surface(width: 4, height: 2, nv12: nil) }
    GPUI.build { |ui| ui.native_view(:pdf, "text", width: 12, height: 12) }
    GPUI.build { |ui| ui.canvas(width: 20, height: 20) { |p| p.gradient(0, 0, 10, 10, from: "a", to: "b", space: :lab) } }
    GPUI.build { |ui| ui.canvas(width: 20, height: 20) { |p| p.shadow(0, 0, 10, 10, color: "#ffffff", inset: :true) } }
    driver.pressure("hard")
    driver.hover("Press", 1)
    driver.list_item("first")
    driver.measure_container(width: false, height: 12)
    GPUI::Testing::Driver.load_windows(123)
    GPUI.build { |ui| ui.div(display: :none) }
    GPUI.build { |ui| ui.div(tooltip: 1) }
    GPUI.build { |ui| ui.div(on_click: :open) }
    GPUI.build { |ui| ui.interactive_text { |line| line.link("more") } }
    GPUI.build { |ui| ui.interactive_text { |line| line.span(2) } }
    GPUI.build { |ui| ui.svg("file.svg", rotation: :left) }
    GPUI.build { |ui| ui.vector_image("file.svg", tint: 42) }
    GPUI.build { |ui| ui.list(count: 3, scroll_revision: "2") {} }
    GPUI.build { |ui| ui.spring(key: "a", target: 4, property: :color) {} }
    GPUI.build { |ui| ui.opacity_sequence(key: "a", values: ["x"], duration_ms: 300) {} }
    driver.press_link(123)
    GPUI.build { |ui| ui.button("Bad", focus_key: []) {} }
    GPUI.build { |ui| ui.list(count: 4, focus_key: false) {} }
    GPUI.build { |ui| ui.uniform_list(count: 4, item_key: ->(_) { false }) {} }
    GPUI.build { |ui| ui.list(count: 4, item_key: 4) {} }
    GPUI.build { |ui| ui.container_query(focus_key: 1.5) {} }
    GPUI.build { |ui| ui.uniform_list(count: 1, focus_key: :inbox, item_key: ->(i) { i.to_s }) { |row, _| row.button("Open", focus_key: :open) {} } }
    GPUI.build { |ui| ui.interactive(on_release_out: "drag") {} }
    GPUI.build { |ui| ui.interactive(on_release_out: ->(event) { event.pressure }) {} }
    GPUI.build { |ui| ui.opacity_sequence(key: "p", values: [0, 1], duration_ms: 20, repeat: 1) {} }
    GPUI.build { |ui| ui.opacity_sequence(key: "p", values: [0, 1], duration_ms: 20, easing: :reverse) {} }
    GPUI.build { |ui| ui.spring_phase(key: "a", target: "0", stops: [[1, "#123456"], [2, "#112233"]]) {} }
    GPUI.build { |ui| ui.spring_phase(key: "a", target: 0, stops: [[1, 0], [2, "#112233"]]) {} }
    GPUI.desktop.resize("640", 480)
    GPUI.desktop.hide_application(4)
    GPUI::WindowFeatures.new(show: "false")
    GPUI.build { |ui| ui.sprite(GPUI::SpriteAsset.new("a"), color: "#112233", motion: :rotate, period_ms: 30, easing: :spin) }
    driver.pointer(:release_out, x: -1, y: 0)
    GPUI.build { |ui| ui.interactive(on_release_out: ->(event) { event.x.negative? }) {} }
    GPUI.build { |ui| ui.spring_phase(key: "a", target: 0, stops: [[1, "#f97316"], [2, "#22c55e"]]) {} }
    GPUI.build { |ui| ui.opacity_sequence(key: "p", values: [0.4, 1], duration_ms: 12, repeat: true, easing: :ease_in_out) {} }
    GPUI.desktop.resize(640, 480)
    GPUI::WindowFeatures.new(show: false)
    GPUI::PixelBuffer.from_planes(width: 2, height: 2, luma: "", chroma: "", luma_stride: "2")
    GPUI.build { |ui| ui.surface(:owned) }
    GPUI::ImageProvider.new(capacity: "1")
    GPUI::ImageProvider.new.load(1)
    GPUI::ImageRegistry.new.register("bin") { |path| path.abs }
    GPUI::Image.extensions_for(:unknown)
    GPUI::ImageStyle.new(grayscale: 1)
    GPUI.build { |ui| ui.image_content { |body| body.button(1) {} } }
    GPUI.build { |ui| ui.svg(:logo, assets: "not a provider") }
    GPUI.build { |ui| ui.svg("a", alpha_easing: ->(value) { value.upcase }) }
    GPUI::ScopeAction.new("string")
    GPUI.desktop.dispatch_action(:open)
    GPUI::DragChannel.new(false)
    GPUI::Accessibility.node(:list, active_child: 4)
    GPUI::Accessibility.node(:button, requests: {click: ->(request) { request.unknown }})
    GPUI.build { |ui| ui.interactive_text { |line| line.span("A", on_hover: "hover") } }
    GPUI::ListState.new(count: 1).observe_items(:all)
    GPUI::ListState.new(count: 1).splice_focusable(0...1, ["row"])
    GPUI::UniformListDecoration.interactive { |ui, _| ui.text(1) }
    GPUI.build { |ui| ui.uniform_list(count: 4, row_height: :fit) {} }
    GPUI.build { |ui| ui.rich_text { |line| line.run("x") } }
    GPUI.build { |ui| ui.rich_text { |line| line.font_family(0...1, :mono) } }
    GPUI.build { |ui| ui.text_layout("A", id: "x") { |report| report.position_for_index("x") } }
    GPUI.build { |ui| ui.text_layout("A", id: "x") { |report| report.index_for_position(1, nil) } }
    GPUI.build { |ui| ui.with_animation(key: "a", animation: GPUI::Animation.new(duration_ms: 80), render_frame: ->(frame) { frame.content { |body| body.text(1) } }) }
    GPUI::Interactivity.new { |_, frame, _| frame.style.font_size.upcase }
    GPUI.map_element { |child, _| child.mount(123) }
    GPUI.build { |ui| ui.auxiliary(on_aux_click: :click) {} }
    GPUI.build { |ui| ui.draggable("x", external_drag_payload: ->(data) { data.upcase }) {} }
    GPUI::PixelBuffer.new(width: 2, height: 2, nv12: "sample").with_native { |buffer| buffer.pointer }
    GPUI::PixelBuffer.new(width: 2, height: 2, nv12: "sample").with_native { |buffer| GPUI.build { |ui| ui.surface(buffer, nv12: "") } }
    GPUI::PixelBuffer.new(width: 2, height: 2, nv12: "sample").with_native { |buffer| GPUI.build { |ui| ui.surface(buffer, size: [4, 6]) } }
    GPUI.map_element { |child, body| child.mount(body) }
    GPUI.style(width: :half)
    GPUI.style(flex_shrink: "0")
    GPUI.style(column_span: "2")
    GPUI.style(font_size: :large)
    GPUI.style(white_space: :fixed)
    GPUI.style(hover: false)
    GPUI.style(shadow: "dark")
    GPUI.gradient(from: 1, to: "blue")
    GPUI.pattern(color: "blue", gap: false)
    GPUI.shadow(spread: :wide)
    GPUI.build { |ui| ui.grid(rows: :two) {} }
    GPUI.build { |ui| ui.div(display: :grid, columns: "three") }
    GPUI.build { |ui| ui.div(tooltip: 12) }
    GPUI.build { |ui| ui.div(active: true) }
    GPUI::Path.new { |p| p.arc_to(1, 2, rx: "2", ry: 1) }
    GPUI::Drawing.new(10, 10).polyline([[1, 2], [3, 4]], dash: true, color: "#112233")
    GPUI::Drawing.new(10, 10).text(1, 2, "Label", color: "#112233", align: :bottom)
    GPUI::Drawing.new(10, 10).circle(1, 2, 3, fill: "#112233", opacity: :dim)
    GPUI::Drawing.new(10, 10).gradient_path("path", from: "#112233", to: "#111111")
    GPUI.build { |ui| ui.web_view("https://example.com") }
  RUBY
  log, status = Tempfile.create("Steepfile-", ".") do |config|
    original = File.read("Steepfile")
    check = "check #{ENV.fetch("GPUI_LSP_FOLDER", "examples").dump}"
    abort "missing Steep target: #{check}" unless original.include?(check)

    config.write(original.sub(check, "check #{File.basename(dir).dump}"))
    config.flush
    Open3.capture2e("steep", "check", "-j1", "--steepfile=#{config.path}", path)
  end
  lines = log.scan(/#{Regexp.escape(File.basename(path))}:(\d+):/).flatten.map(&:to_i)
  expected = [2, *(4..15), *(17..24), *(30..34), *(36..40), 42, 43, *(46..50), *(52..57), 59, 60]
  expected.concat([*(64..67), *(69..72)])
  expected.concat((74..80).to_a)
  expected.concat([83, 84, *(88..96)])
  expected.concat((101..103).to_a)
  expected.concat([*(115..124), *(128..134), *(136..143)])
  expected.concat((144..162).to_a)
  # allium:GPUI/DeskTypes
  expected.concat((163..187).to_a)
  expected.concat((188..234).to_a)
  expected.concat((236..245).to_a)
  expected.concat((252..282).to_a)
  expected.concat((285..304).to_a)
  abort "#{log}\nUnexpected diagnostics: #{lines.uniq.sort.inspect}" unless status.exitstatus == 1 && lines.uniq.sort == expected
  puts "Rejected all #{expected.size} invalid calls"
end
