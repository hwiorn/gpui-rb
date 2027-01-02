# frozen_string_literal: true

require "language_server/protocol"
require "open3"
require "timeout"
require "uri"

# A Windows path starts with its drive.
root = URI::File.build(path: URI::DEFAULT_PARSER.escape(Dir.pwd.sub(/\A(?=[A-Z]:)/i, "/"))).to_s
stdin, stdout, process = Open3.popen2("steep", "langserver", "-j", "1")
writer = LanguageServer::Protocol::Transport::Io::Writer.new(stdin)
reader = LanguageServer::Protocol::Transport::Io::Reader.new(stdout)
request = lambda do |id, method, params|
  Timeout.timeout(30, nil, "Steep request #{id} (#{method}) timed out") do
    writer.write(id:, method:, params:)
    reader.read do |response|
      next unless response[:id] == id

      raise response[:error].inspect if response[:error]
      return response.fetch(:result)
    end
    raise "Steep closed during #{method}"
  end
end

id = 1
begin
  # Bound the whole suite separately from a stalled request across hundreds of edits.
  Timeout.timeout(180, nil, "Steep completion suite timed out") do
    request.call(1, "initialize", { processId: Process.pid, rootUri: root, capabilities: {} })
    writer.write(method: "initialized", params: {})
    query = lambda do |method, snippet|
      id += 1
      uri = "#{root}/#{ENV.fetch("GPUI_LSP_FOLDER", "examples")}/completion_#{id}.rb"
      before, after = snippet.split("~", 2)
      position = { line: before.count("\n"), character: before.lines.last.chomp.length }
      document = { uri:, languageId: "ruby", version: 1, text: "" }
      writer.write(method: "textDocument/didOpen", params: { textDocument: document })
      writer.write(method: "textDocument/didChange", params: {
        textDocument: { uri:, version: 2 }, contentChanges: [{ text: before + after }]
      })
      request.call(id, "textDocument/#{method}", { textDocument: { uri: }, position: })
    end

    complete = lambda do |snippet, expected|
      result = query.call("completion", snippet)
      items = result.is_a?(Hash) ? result.fetch(:items) : Array(result)
      missing = expected - items.map { |item| item.fetch(:label) }
      raise "#{snippet}: missing #{missing.inspect}" unless missing.empty?
      puts "#{snippet.lines.find { |line| line.include?("~") }.strip} → #{expected.join(" ")}"
    end

    methods = %w[text button column row component memoized checkbox tabs table input field date_picker canvas
                 virtual_table center grid scroll viewport image fade dock svg draggable drop_target
                 choice stepper progress tree virtual_tree file_drop rich_text vector_image video split interactive slider picker data_grid line_plot candlestick_plot
                 anchored deferred tab_group list uniform_list container_query surface sprite image_cache
                 gallery_image gif native_view web_view div interactive_text spring spring_phase opacity_sequence
                 event_scope custom_element text_layout measured_canvas accessible img svg_data with_animation
                 with_animations with_spring scroll_anchor image_content cached_image rich_text_layout auxiliary]
    nested = ->(body) { "GPUI.build do |ui|\nui.column do |child|\n#{body}\nend\nend\n" }
    complete.call("GPUI.build do |ui|\nui.~\nend", methods)
    complete.call(nested.call("child.~"), methods)
    complete.call(nested.call('child.text("title", we~)'), ["weight:"])
    complete.call("GPUI.~", %w[desktop tooltip map_element gradient pattern checkerboard shadow])
    complete.call("GPUI::Path.new { |path| path.~ }", %w[move_to line_to curve_to cubic_bezier_to arc_to close])
    complete.call("GPUI.gradient(from: '#222222', to: '#eeeeee', an~)", %w[angle:])
    complete.call("GPUI.shadow(sp~)", %w[spread:])
    complete.call(nested.call('child.div(display: :grid, col~) {}'), %w[columns:])
    complete.call(nested.call('child.div(act~) {}'), %w[active:])
    complete.call(nested.call('child.grid(columns: 3, ro~) {}'), %w[rows:])
    complete.call("GPUI.style(column_~)", %w[column_span: column_start: column_end:])
    complete.call("GPUI.style(row_~)", %w[row_span: row_start: row_end:])
    complete.call("GPUI.style(margin_~)", %w[margin_left: margin_right: margin_x: margin_y: margin_top: margin_bottom:])
    complete.call("GPUI.style(flex_~)", %w[flex_basis: flex_shrink:])
    complete.call("GPUI.style(sh~)", %w[shadow:])
    complete.call("GPUI.style(wh~)", %w[white_space:])
    complete.call("GPUI.style(fo~)", %w[font_size:])
    complete.call("GPUI.map_element { |element, body| element.~ }", %w[content mount])
    complete.call("GPUI.map_element { |element, body| body.~ }", %w[div column button])
    complete.call(nested.call("child.auxiliary(on_~) {}"), %w[on_aux_click: on_aux_event:])
    complete.call(nested.call("child.draggable('note', ex~) {}"), %w[external_drag_payload:])
    pixels = 'GPUI::PixelBuffer.new(width: 2, height: 2, nv12: "sample")'
    complete.call("#{pixels}.~", %w[with_native nv12 width height])
    complete.call("#{pixels}.with_native { |buffer| buffer.~ }", %w[width height closed?])
    complete.call("GPUI::Image.~", %w[extensions extensions_for])
    complete.call("GPUI::Animation.new(duration_ms: 80).~", %w[repeat repeat_synced with_easing with_steps with_max_fps])
    complete.call("GPUI::ImageStore.new.~", %w[load length remove clear remove_asset empty?])
    complete.call("GPUI::ScrollHandle.new.~", %w[bounds scroll_to_item scroll_to_bottom anchor logical_scroll_top])
    complete.call("GPUI::UniformListScrollHandle.new.scroll_to_item(1, st~)", %w[strategy: strict:])
    complete.call("GPUI::ListState.new(count: 4).~", %w[scroll_to_reveal_item reset splice remeasure_items set_follow_mode
                                                         observe_items unobserve_items clear_observations observed_items focus_handle])
    complete.call(nested.call('child.text("label", ac~)'), %w[accessible:])
    complete.call(nested.call('child.image("ridge.png", fa~)'), %w[fallback:])
    complete.call(nested.call('child.image_bytes("data", fa~)'), %w[fallback:])
    complete.call(nested.call('child.image_status { |panel| panel.~ }'), %w[text])
    complete.call(nested.call('child.rich_text_layout(id: "x", on_layout: ->(_probe) {}) { |line| line.~ }'), %w[span run highlight font_family])
    complete.call(nested.call('child.draggable("row", pre~) {}'), %w[preview:])
    complete.call("GPUI::DragPayload.new(kind: 'row', data: {}).~", %w[kind data])
    complete.call("GPUI::Accessibility.node(:button, dis~)", %w[disabled:])
    complete.call(nested.call('child.with_animation(key: "progress", re~)'), %w[render_frame:])
    complete.call("GPUI::UniformListDecoration.overlay { |ui, view| view.~ }", %w[first limit row_y])
    complete.call("GPUI::UniformListDecoration.overlay { |ui, view| ui.~ }", %w[text canvas])
    complete.call(nested.call('child.svg_data("icon", al~)'), %w[alpha: alternate: alpha_easing:])
    complete.call(nested.call("child.uniform_list(count: 3, wi~) {}"), %w[width: width_from_item:])
    complete.call(nested.call('child.event_scope(key: "x", ca~) {}'), %w[capture:])
    complete.call(nested.call('child.button("Tip", ho~) {}'), %w[hover_mode:])
    complete.call(nested.call('child.measured_canvas { |pen, bounds, data| bounds.~ }'), %w[x y width height])
    complete.call(nested.call('child.text_layout("A", id: "heading") { |report| report.~ }'), %w[positions lines hits wrapped_text
                                                                                                        line_layouts line_layout_for_index position_for_index index_for_position])
    complete.call("GPUI::Accessibility.node(:button, nu~)", %w[numeric_value:])
    complete.call("GPUI::Interactivity.new { |pen, frame, prepared| frame.style.~ }", %w[hovered background opacity visible
                                                                                             font_size padding_x text_align border_width overflow])
    provider = "GPUI::ImageProvider.new"
    complete.call("#{provider}.~", %w[store capacity resolve load remove invalidate generation])
    complete.call("#{provider}.load(:cover).~", %w[path get use_image])
    complete.call("GPUI::ImageRegistry.new.~", %w[register extensions loader_for])
    complete.call("GPUI::ImageRegistry.new.register('pic') { |path| path.~ }", %w[downcase end_with?])
    complete.call(nested.call('child.image("art", im~)'), %w[image_style:])
    complete.call(nested.call('child.img("art", re~)'), %w[registry:])
    complete.call(nested.call('child.image_content { |body| body.~ }'), %w[button image text])
    complete.call("GPUI::PixelBuffer.from_planes(ch~)", %w[chroma: chroma_stride:])
    complete.call(nested.call("child.svg(:logo, as~)"), %w[assets:])
    complete.call(nested.call('child.vector_image(:logo, as~)'), %w[assets:])
    complete.call("GPUI::ScopeAction.new(:reset, pa~)", %w[payload:])
    complete.call("GPUI::EventScope.de~", %w[debug_selectors?])
    complete.call(nested.call('child.event_scope(key: :key, ac~) {}'), %w[actions:])
    complete.call(nested.call("child.draggable(1, ch~) {}"), %w[channel:])
    complete.call("GPUI::DragChannel.new(String).~", %w[accepts?])
    complete.call("GPUI::Accessibility.node(:list, ac~)", %w[active_child: actions:])
    complete.call("GPUI::Accessibility.node(:button, requests: {click: ->(request) { request.~ }})",
                  %w[action kind target_id data])
    complete.call(nested.call('child.interactive_text { |text| text.span("a", on_~) }'), %w[on_hover:])
    complete.call("GPUI::ListState.new(count: 4).focus_handle.~", %w[index focused? focus])
    complete.call("GPUI::UniformListDecoration.interactive { |ui, view| ui.~ }", %w[text button])
    complete.call("GPUI::UniformListDecoration.interactive { |ui, view| view.~ }", %w[row_y y_flipped logical_scroll_top_index])
    timing = "GPUI::Animation.new(duration_ms: 80)"
    complete.call(nested.call(%{child.with_animation(key: "a", animation: #{timing}, render_frame: ->(frame) { frame.~ })}),
                  %w[progress position segment button content])
    complete.call(nested.call(%{child.with_animation(key: "a", animation: #{timing}, render_frame: ->(frame) { frame.content { |body| body.~ } })}),
                  %w[div button measured_canvas])
    complete.call("GPUI.desktop.~", %w[copy paste choose_paths save_path prompt reveal open_url title=
                                      edited= document_path= open_path add_recent_document request_attention bell copy_image paste_image paste_paths prevent_sleep allow_sleep system_status register_url_scheme
                                      store_credential read_credential delete_credential
                                      window_info displays preview_file show_character_palette
                                      merge_windows move_tab_to_new_window toggle_tab_overview
                                      environment search_text= search_text copy_selection paste_selection
                                      reduce_motion= cursor_hiding= appearance= dock_icon=
                                      hide_other_applications show_other_applications
                                      toggle_borderless_fullscreen titlebar_double_click titlebar_visible=
                                      traffic_lights background= start_resize show_window_menu
                                      input_state platform text_rendering= cancel_drag start_move input_region= tabs tab_group=
                                      load_font font_names warm_fonts font_metrics measure_text
                                      window_state restore_window_state decorations= client_inset= client_corners=
                                      exclusive_zone= paste_metadata focus blur quit check_command drag_cursor= window_cursor=
                                      activate maximize minimize resize hide_application toggle_fullscreen close notify
                                      system_notification dismiss_notification dispatch_action])
    complete.call("GPUI.state(0, ke~)", ["key:"])
    complete.call("GPUI.run(on_~) {}", ["on_open:", "on_resize:", "on_activate:", "on_close_request:", "on_system_event:", "on_open_urls:", "on_appearance:", "on_keystroke:", "on_key_intercept:", "on_visibility:", "on_missing_text:"])
    complete.call("GPUI::Viewport.new(800, 600).~", %w[size on_resize])
    complete.call(nested.call("child.viewport(GPUI::Viewport.new(800, 600), min_~)"), %w[min_height: min_width:])
    complete.call(nested.call("child.viewport(GPUI::Viewport.new(800, 600)) { |box, w, h| w.~ }"), %w[clamp odd?])
    %w[opacity border_width left top text_align truncate line_clamp decoration overflow].each do |keyword|
      complete.call("GPUI.style(#{keyword[0, 2]}~)", ["#{keyword}:"])
    end
    complete.call("GPUI.style(padding_~)", %w[padding_x: padding_y:])
    grid = 'GPUI::DataGrid.new(["Key"], rows: [["a"]])'
    nav = "GPUI::Navigation.new(:home, routes: [:home])"
    doc = 'GPUI::Document.new(name: "sample")'
    driver = 'GPUI::Testing::Driver.new { |ui| ui.text("Ready") }'
    complete.call("GPUI.run(fea~) {}", %w[features:])
    complete.call("GPUI::WindowFeatures.new(tit~)", %w[titlebar: titlebar_drag:])
    complete.call("GPUI::WindowFeatures.new(sh~)", %w[show:])
    complete.call("GPUI::WindowFeatures.~", %w[temporary_hide?])
    complete.call(nested.call("child.interactive(on_release_out: ->(e) { e.~ }) {}"), %w[kind button x y])
    complete.call(nested.call('child.opacity_sequence(key: "x", re~) {}'), %w[repeat:])
    complete.call(nested.call('child.opacity_sequence(key: "x", ea~) {}'), %w[easing:])
    complete.call(nested.call('child.spring_phase(key: "x", st~) {}'), %w[stops:])
    complete.call(nested.call('child.sprite(GPUI::SpriteAsset.new("a"), ea~)'), %w[easing:])
    complete.call("GPUI::Accessibility.~", %w[switch spin_button])
    complete.call("GPUI::GalleryCache.new(capacity: 2).~", %w[fetch clear size hits misses])
    complete.call("GPUI::Testing::Driver.~", %w[load load_windows])
    complete.call("#{driver}.~", %w[list_item measure_container pressure hover press_link])
    complete.call(nested.call('child.button("Go", ta~) {}'), %w[tab_index: tab_stop:])
    complete.call(nested.call('child.button("Go", foc~) {}'), %w[focus: focus_visible: focus_key:])
    complete.call(nested.call("child.list(count: 2, fo~) {}"), %w[focus_key:])
    complete.call(nested.call("child.list(count: 2, it~) {}"), %w[item_key:])
    complete.call(nested.call("child.uniform_list(count: 2, fo~) {}"), %w[focus_key:])
    complete.call(nested.call("child.uniform_list(count: 2, it~) {}"), %w[item_key:])
    complete.call(nested.call("child.container_query(fo~) {}"), %w[focus_key:])
    complete.call(nested.call('child.button("Go", a1~) {}'), %w[a11y:])
    complete.call(nested.call("child.interactive(on_pressure: ->(event) { event.~ }) {}"), %w[pressure stage])
    complete.call(nested.call("child.list(count: 2) { |item, index| item.~ }"), %w[button text])
    complete.call(nested.call("child.uniform_list(count: 2, ro~) {}"), %w[row_height:])
    complete.call(nested.call("child.container_query { |box, width, height| width.~ }"), %w[clamp odd?])
    complete.call(nested.call("child.anchored(an~) {}"), %w[anchor:])
    complete.call(nested.call("child.deferred(pr~) {}"), %w[priority:])
    complete.call(nested.call("child.image_cache(:photos, ge~) {}"), %w[generation:])
    complete.call(nested.call("child.surface(width: 2, height: 2, nv~)"), %w[nv12:])
    complete.call(nested.call("child.div(gro~)"), %w[group: group_hover:])
    complete.call(nested.call("child.div { |body| body.~ }"), %w[div button text])
    complete.call(nested.call("child.interactive_text { |line| line.~ }"), %w[span link])
    complete.call(nested.call('child.spring(key: "bar", target: 20, da~) {}'), %w[damping:])
    complete.call(nested.call('child.svg("file.svg", ro~)'), %w[rotation:])
    complete.call(nested.call('child.svg("file.svg", ti~)'), %w[tint:])
    complete.call(nested.call("child.list(count: 100, sc~) {}"), %w[scroll_to: scroll_revision:])
    # allium:GPUI/DeskTypes
    calendar = 'GPUI::Calendar.new("2028-02-29")'
    chart = "GPUI::ChartViewport.new(count: 100)"
    complete.call("#{calendar}.~", %w[value month move select])
    complete.call("GPUI::Calendar.new('2028-02-29', m~)", %w[min: max:])
    complete.call(nested.call("child.date_picker(#{calendar}) { |iso| iso.~ }"), %w[split upcase])
    complete.call(nested.call("child.date_picker(#{calendar}, da~)"), %w[day_style:])
    complete.call(nested.call("child.date_picker(#{calendar}, day_style: ->(day) { day.~ })"), %w[date enabled selected])
    complete.call("#{chart}.~", %w[range count length cursor live? pan seek zoom live!])
    complete.call("#{chart}.pan(-1).zoom(30).~", %w[range cursor live!])
    complete.call("GPUI::ChartViewport.new(count: 240, m~)", %w[min_length: max_length:])
    complete.call("#{grid}.~", %w[search selected_key update sort_by replace apply revision])
    complete.call("#{grid}.apply(in~)", %w[insert:])
    complete.call("#{grid}.apply(re~)", %w[revision:])
    complete.call("#{grid}.sort_by(0, dir~)", ["direction:"])
    complete.call(nested.call("child.data_grid(#{grid}, wi~)"), ["widths:"])
    complete.call(nested.call("child.data_grid(#{grid}) { |row| row.~ }"), %w[join each])
    complete.call("#{nav}.~", %w[current push back forward reset revision])
    complete.call("#{doc}.~", %w[find find_next find_previous go_to replace_all dirty? line_count save undo redo export_copy])
    complete.call("#{doc}.go_to(line: 1, co~)", %w[column:])
    complete.call("GPUI::Document.im~", ["import"])
    complete.call("GPUI::Document.import(pa~)", ["path:"])
    complete.call("#{doc}.export_copy(pa~)", ["path:"])
    complete.call(nested.call("child.input(#{doc}, vis~)"), ["visible_lines:"])
    complete.call(nested.call("child.input(#{doc}, li~)"), ["line_numbers:"])
    complete.call(nested.call("child.candlestick_plot([[2,3,1,2]], vo~)"), ["volume:"])
    complete.call(nested.call("child.candlestick_plot([[2,3,1,2]], cur~)"), %w[cursor: cursor_color:])
    complete.call(nested.call("child.line_plot([2,3], cur~)"), %w[cursor: cursor_color:])
    complete.call("GPUI::Testing::Driver.lo~", ["load"])
    complete.call("#{driver}.~", %w[press fill submit refresh snapshot select_row activate_row text? close command
                                  drag pending_requests reply pointer key])
    complete.call("#{driver}.pointer(:wheel, de~)", %w[delta_x: delta_y:])
    complete.call("#{driver}.key(:key_down, 'a', rep~)", %w[repeat:])
    # allium:GPUI/WorkbenchTypes
    form = 'GPUI::Form.new(name: "")'
    history = 'GPUI::History.new("draft")'
    store = 'GPUI::JsonStore.new("items.json", format: "items")'
    complete.call("#{form}.~", %w[values errors dirty? valid? load submit reset])
    complete.call("#{form}[:name].~", %w[value required validate valid? error])
    complete.call("#{form}[:name].validate { |name| name.~ }", %w[strip upcase])
    complete.call("#{form}.submit { |values| values.fetch(:name).~ }", %w[downcase upcase])
    complete.call(nested.call("child.field('Name', #{form}[:name], on_~)"), %w[on_change: on_submit:])
    complete.call(nested.call("child.field('Name', #{form}[:name], hi~)"), ["hint:"])
    complete.call("#{history}.~", %w[commit revision value dirty? save undo undo? redo redo? reset])
    complete.call("#{history}.commit('new', re~)", ["revision:"])
    complete.call("#{history}.value.~", %w[strip upcase])
    complete.call("#{store}.~", %w[read write path])
    complete.call("GPUI::JsonStore.new('items.json', ma~)", ["max_bytes:"])
    complete.call("#{driver}.drag(0, t~)", ["to:"])
    complete.call("#{driver}.press('Open', oc~)", ["occurrence:"])
    complete.call("#{driver}.select_row(0, ta~)", ["table:"])
    complete.call("GPUI.tasks.animate(GPUI.state(1), to: 5, dur~)", ["duration:"])
    complete.call("GPUI.desktop.system_notification('T', ta~)", ["tag:"])
    complete.call(nested.call('child.interactive(on_~) {}'), %w[on_press: on_release: on_release_out: on_move: on_wheel: on_key_down: on_key_up:])
    complete.call(nested.call('child.input(GPUI.state(""), hi~)'), %w[highlights:])
    complete.call(nested.call('child.split(GPUI.state(100), mi~) {}'), ["min_pane:"])
    complete.call("GPUI.desktop.choose_paths(mu~) {}", ["multiple:"])
    complete.call(nested.call('child.input(GPUI.state(""), on_~)'), %w[on_change: on_submit:])
    complete.call(nested.call('child.input(GPUI.state("")).~'), %w[wrap read_only on_submit on_change])
    complete.call(nested.call('child.button("ok") {}.~'), %w[disabled tooltip appearance])
    complete.call(nested.call('child.video("clip.mov").~'), %w[playing loop path])
    complete.call(nested.call('child.rich_text { |run| run.~ }'), %w[span])
    complete.call(nested.call('child.rich_text { |run| run.span("hi", it~) }'), ["italic:"])
    drop = ->(body) { nested.call("child.file_drop(on_drop: ->(paths) { #{body} }) {}") }
    hover = query.call("hover", drop.call("pa~ths.join"))
    raise hover.inspect unless hover.dig(:contents, :value).include?("::Array[::String]")
    complete.call(drop.call("paths.~"), %w[join each])
    complete.call(nested.call('child.file_drop(on_~) {}'), ["on_drop:"])
    complete.call(nested.call('child.virtual_table(GPUI::TableModel.new(["x"], count: 1) { ["x"] }).~'),
                  %w[selected activation widths alignments])
    model = 'GPUI::TableModel.new(["x"], count: 1) { ["x"] }'
    picker = 'GPUI::Picker.new(["A", "B"], selected: GPUI.state("A"))'
    complete.call(nested.call("child.virtual_table(#{model}, al~)"), ["alignments:"])
    complete.call(nested.call("child.virtual_table(#{model}, wi~)"), ["widths:"])
    complete.call(nested.call("child.virtual_table(#{model}, fo~)"), ["focus_key:"])
    complete.call(nested.call("child.virtual_table(#{model}, sh~)"), ["show_header:"])
    complete.call(nested.call('child.interactive(fo~) {}'), ["focus_key:"])
    complete.call(nested.call('child.slider("Level", GPUI.state(0), fo~)'), ["focus_key:"])
    complete.call(nested.call('child.slider("Level", GPUI.state(0), st~)'), ["step:"])
    complete.call(nested.call('child.slider("Level", GPUI.state(0), min: 0, max: 10) { |n| n.~ }'), %w[odd? even?])
    complete.call('GPUI::Picker.new(["A"], se~)', ["selected:"])
    complete.call("#{picker}.~", %w[selected query])
    complete.call(nested.call(%(child.picker("Item", #{picker}, he~))), ["height:"])
    complete.call(nested.call(%(child.picker("Item", #{picker}) { |s| s.~ })), %w[upcase downcase])
    complete.call(nested.call("child.interactive(on_key_down: ->(key) { key.~ }) {}"),
                  %w[kind key shift control alt platform repeat])
    complete.call("GPUI::Commands.new.~", %w[register dispatch menu])
    complete.call("GPUI.tasks.~", %w[after every async animate])
    complete.call("GPUI.tasks.async { 42 }.~", %w[on_success on_error cancel])
    complete.call(nested.call("child.canvas(width: 10, height: 10) do |pen|\npen.~\nend"),
                  %w[line circle rect image clip text polyline polygon gradient gradient_polygon shadow pattern path gradient_path])
    complete.call(nested.call('child.canvas(width: 40, height: 40) { |pen| pen.text(1, 2, "X", ov~) }'), %w[overflow:])
    complete.call(nested.call('child.canvas(width: 40, height: 40) { |pen| pen.text(1, 2, "X", al~) }'), %w[align:])
    complete.call(nested.call('child.canvas(width: 40, height: 40) { |pen| pen.polyline([], da~) }'), %w[dash:])
    complete.call(nested.call('child.canvas(width: 40, height: 40) { |pen| pen.text(1, 2, "X", si~) }'), %w[size:])
    complete.call("GPUI::Commands.new.register(:save, sh~) {}", ["shortcut:"])

    [
      ["GPUI.desktop.choose_paths(~multiple: true) {}", "?multiple: bool", "cancel"],
      [nested.call('child.input(GPUI.state(""), ~wrap: false)'), "?wrap: bool", "multiline"],
      [nested.call('child.text("title", ~size: 12)'), "?weight: ::GPUI::weight", ":bold"],
      [nested.call('child.uniform_list(~count: 10) {}'), "?row_height: ::Integer | :auto", "width_from_item"],
      [nested.call('child.surface(~width: 4, height: 2, nv12: "")'), "nv12: ::String", "CoreVideo"],
      ['GPUI::Commands.new.register(:save, ~shortcut: "cmd-s") {}', "?shortcut: ::String | nil", "cmd-s"]
    ].each do |snippet, label, hint|
      result = query.call("signatureHelp", snippet)
      signature = result.fetch(:signatures).fetch(result.fetch(:activeSignature))
      parameters = signature.fetch(:parameters).map { |param| param.fetch(:label) }
      raise signature.inspect unless parameters.include?(label) && signature.dig(:documentation, :value)&.include?(hint)
      puts signature.fetch(:label)
    end

    [
      [nested.call("child.date_~picker(#{calendar})"), "::GPUI::Calendar", "YYYY-MM-DD"],
      ["#{chart}.pa~n(-1)", "::Integer", "offset"],
      ["#{grid}.ap~ply(delete: ['a'])", "bool", "Atomic"],
      ["#{doc}.go_~to(line: 1)", "::Range[::Integer]", "grapheme"],
      ["#{driver}.poin~ter(:press, x: 1, y: 2)", "::Integer", "pixel"],
      [nested.call('child.canvas(width: 40, height: 40) { |pen| pen.te~xt(1, 2, "X", color: "#ffffff") }'), "::String", "UTF-8"],
      [nested.call("child.data_~grid(#{grid})"), "::GPUI::DataGrid", "virtual"],
      [nested.call("child.line_~plot([1,2], width: 80, height: 60)"), "::GPUI::Canvas", "samples"],
      ["#{doc}.fi~nd('a')", "::Range[::Integer]", "grapheme"],
      ["#{nav}.rev~ision", "::Integer", "stale"],
      ["#{driver}.pre~ss('Save')", "::String", "button"],
      ["#{driver}.dr~ag(0, to: 1)", "::Integer", "drop_target"],
      [nested.call("child.fi~eld('Name', #{form}[:name])"), "::GPUI::Field", "validation"],
      ["#{form}[:name].val~idate { |name| nil }", "::String", "message"],
      ["#{history}.com~mit('new')", "::Integer", "stale"],
      ["#{store}.wr~ite({})", "::Integer", "revision"],
      [nested.call('child.sli~der("Level", GPUI.state(0), min: 0, max: 10)'), "::GPUI::State[::Integer]", "arrows"],
      [nested.call(%(child.pic~ker("Item", #{picker}))), "::GPUI::Picker", "activation"],
      [nested.call("child.interactive(on_key_down: ->(event) { ev~ent.key }) {}"), "::GPUI::KeyEvent", "event"],
      [nested.call('child.check~box("abc", GPUI.state(true))'), "::GPUI::State[bool]", "Toggle"],
      [nested.call('child.rich_~text { |run| run.span("hi") }'), "::GPUI::Inline", "paragraph"],
      [nested.call('child.file_~drop(on_drop: ->(paths) {}) {}'), "::Array[::String]", "external"],
      [nested.call("child.container_~query {}"), "::GPUI::ContainerQuery", "logical pixels"],
      [nested.call("child.lis~t(count: 1) {}"), "::GPUI::VirtualList", "Variable-height"],
      [nested.call('child.web_~view(GPUI::WebView.new)'), "::GPUI::WebPage", "fills its parent"],
      [nested.call('child.nativ~e_view(:text, "A", width: 80, height: 80)'), "::GPUI::Embedded", "WKWebView"],
      [nested.call("child.ancho~red(x: 1, y: 2) {}"), "::GPUI::Anchored", "window-relative"],
      [nested.call("child.di~v {}"), "::GPUI::Div", "group_hover"],
      [nested.call('child.spr~ing(key: "bar", target: 20) {}'), "::GPUI::Spring", "velocity"],
      [nested.call('child.spring_~phase(key: "bar", target: 0, stops: []) {}'), "::GPUI::Spring", "momentum"],
      [nested.call('child.opacity_~sequence(key: "p", values: [0, 1], duration_ms: 12) {}'), "::GPUI::OpacitySequence", "seamless"],
      [nested.call("child.interactive(on_release_out: ->(event) { ev~ent.x }) {}"), "::GPUI::PointerEvent", "event"],
      ['GPUI.desktop.re~size(640, 480)', "::Integer", "logical pixels"],
      [nested.call("child.interactive_~text {}"), "::GPUI::LinkText", "clickable"],
      ["GPUI::PixelBuffer.from_~planes(width: 2, height: 2, luma: '', chroma: '')", "::GPUI::PixelBuffer", "Strides"],
      ["GPUI::ListState.new(count: 3).observe_~items(1)", "::Range[::Integer]", "indices"],
      [nested.call('child.image_~content { |body| body.text("Retry") }'), "::GPUI::ImageStatus", "mounted"],
      ['GPUI.des~ktop', "::GPUI::Desktop", "UI thread"],
      ['GPUI.desktop.choose_~paths {}', "::Array[::String]", "cancel"]
    ].each do |snippet, type, hint|
      hover = query.call("hover", snippet)
      markdown = hover.dig(:contents, :value)
      raise hover.inspect unless markdown.include?(type) && markdown.include?(hint)
      puts "Hover: #{type} — #{hint}"
    end
  end
ensure
  begin
    Timeout.timeout(5) do
      request.call(id + 1, "shutdown", nil)
      writer.write(method: "exit", params: nil)
    end
  ensure
    stdin.close
    stdout.close
    unless process.join(5)
      Process.kill("TERM", process.pid)
      raise "Steep shutdown timed out"
    end
  end
end
raise "Steep failed" unless process.value.success?
