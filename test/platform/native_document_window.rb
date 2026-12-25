# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"
require "tmpdir"

class PlatformDocumentWindowTest < Minitest::Test
  def trace(*steps, **options, &view)
    app = GPUI::Windows.new
    app.window(**options, &(view || ->(ui) { ui.text("x") }))
    GPUI.instance_variable_set(:@windows, app)
    JSON.parse(GPUI.test_document_window(app.frames, JSON.generate(steps)))
  ensure
    app&.shutdown
    GPUI.instance_variable_set(:@windows, nil)
    error = GPUI.instance_variable_get(:@callback_error)
    GPUI.instance_variable_set(:@callback_error, nil)
    raise error if error
  end

  # allium:GPUI/CloseRequest
  def test_native_close_follows_the_answer
    answers = [false, true]
    assert_equal [false, true, false, false], trace("close", "open", "close", "open", on_close_request: -> { answers.shift })
    assert_empty answers
  end

  def test_no_close_handler_without_the_option
    # GPUI reports false when no handler exists; the window then closes normally.
    assert_equal [false], trace("close")
  end

  # allium:GPUI/CloseRequest
  def test_accepted_close_runs_queued_commands_first
    accept = lambda do
      GPUI.desktop.open_path("/mock/last.txt")
      true
    end
    assert_equal [false, false, "/mock/last.txt"], trace("close", "open", "opened", on_close_request: accept)
  end

  # allium:GPUI/CloseRequest
  def test_close_exception_keeps_its_identity
    problem = IOError.new("close failure")
    caught = assert_raises(IOError) { trace("close", on_close_request: -> { raise problem }) }
    assert_same problem, caught
    assert_raises(TypeError) { trace("close", on_close_request: -> {}) }
  end

  # allium:GPUI/WindowActivation
  def test_native_activation_changes_are_reported
    seen = []
    trace("activate", "deactivate", "activate", on_activate: ->(active) { seen << active })
    assert_equal [true, false, true], seen
  end

  # allium:GPUI/DocumentState
  # allium:GPUI/DocumentServices
  def test_document_commands_reach_the_window
    set = lambda do
      GPUI.desktop.edited = true
      GPUI.desktop.document_path = "/mock/notes.txt"
      GPUI.desktop.add_recent_document("/mock/notes.txt")
      GPUI.desktop.open_path("/mock/notes.txt")
      GPUI.desktop.request_attention
      GPUI.desktop.bell
    end
    # The test platform cannot report the edited mark, attention or the bell.
    assert_equal ["/mock/notes.txt", "/mock/notes.txt"], trace("path", "opened", on_open: set)
    assert_equal [nil], trace("path", on_open: -> { set.call; GPUI.desktop.document_path = nil })
  end

  # allium:GPUI/CopyImage
  # allium:GPUI/PasteImage
  def test_clipboard_image_round_trip
    gif = "GIF89a\x01\x00\x01\x00\x00\x00\x00;".b
    seen = []
    ask = lambda do
      GPUI.desktop.copy_image(gif)
      GPUI.desktop.paste_image { |image| seen << image&.bytes }
      GPUI.desktop.paste_paths { |paths| seen << paths }
      GPUI.desktop.paste { |text| seen << text }
      GPUI.desktop.copy("words")
      GPUI.desktop.paste_image { |image| seen << image }
    end
    assert_equal ["gif"], trace("image", on_open: -> { GPUI.desktop.copy_image(gif) })
    trace("open", on_open: ask)
    assert_equal [gif, nil, nil, nil], seen
  end

  # allium:GPUI/PasteImage
  # allium:GPUI/PastePaths
  def test_clipboard_content_from_other_programs
    seen = []
    ask = lambda do
      GPUI.desktop.paste_paths { |paths| seen << paths }
      GPUI.desktop.paste_image { |image| seen << image&.bytes }
      false
    end
    trace("copy files", "close", "copy tiff", "close", "copy svg", "close", "copy huge", "close", on_close_request: ask)
    # allium:GPUI/ImageFormats
    assert_equal [["/mock/一", "/mock/two"], nil, nil, "II*\0".b, nil, nil, nil, nil], seen
  end

  # allium:GPUI/KeepAwake
  def test_sleep_prevention_is_held_replaced_and_released
    seen = []
    keep = -> { GPUI.desktop.prevent_sleep("Exporting") { |granted| seen << granted } }
    assert_equal [1, 0], trace("awake", "close window", on_open: keep)
    assert_equal [1], trace("awake", on_open: -> { 2.times { keep.call } })
    assert_equal [0], trace("awake", on_open: -> { keep.call; GPUI.desktop.allow_sleep })
    assert_equal [true, true], seen
  end

  # allium:GPUI/KeepAwake
  def test_late_grants_are_held_or_released
    seen = []
    keep = -> { GPUI.desktop.prevent_sleep("Exporting") { |granted| seen << granted } }
    steps = [keep, -> { GPUI.desktop.allow_sleep }, keep, -> { GPUI.desktop.allow_sleep }]
    ask = -> { steps.shift.call; false }
    # Release after the grant, then before it.
    assert_equal [false, 1, false, 0, false, false, 0],
      trace("delay awake", "close", "wait", "awake", "close", "awake", "close", "close", "wait", "awake", on_close_request: ask)
    assert_equal [true], seen
  end

  # allium:GPUI/KeepAwake
  def test_pending_requests_can_be_replaced_refused_or_abandoned
    seen = []
    ask = ->(name) { -> { GPUI.desktop.prevent_sleep("Exporting") { |granted| seen << [name, granted] }; false } }
    names = %w[first second]
    replace = -> { ask.call(names.shift).call }
    assert_equal [false, false, 1], trace("delay awake", "close", "close", "wait", "awake", on_close_request: replace)
    assert_equal [false, 0], trace("delay awake", "refuse awake", "close", "wait", "awake", on_close_request: ask.call("refused"))
    assert_equal [false, 0, 0], trace("delay awake", "close", "close window", "wait", "awake", on_close_request: ask.call("closed"))
    assert_equal [["second", true], ["refused", false]], seen
  end

  # allium:GPUI/KeepAwake
  def test_refused_sleep_prevention_is_reported
    seen = []
    ask = lambda do
      GPUI.desktop.prevent_sleep("Exporting") { |granted| seen << granted }
      false
    end
    assert_equal [false, 0], trace("refuse awake", "close", "awake", on_close_request: ask)
    assert_equal [false], seen
  end

  # allium:GPUI/SystemStatus
  # allium:GPUI/SystemEvents
  def test_status_and_events_reach_ruby
    seen = []
    ask = lambda do |event|
      seen << event
      GPUI.desktop.system_status { |status| seen << status }
    end
    trace("system thermal", on_system_event: ask)
    assert_equal [:thermal, GPUI::SystemStatus.new(power_mode: :unknown, thermal_state: :nominal)], seen
  end

  # allium:GPUI/OpenUrls
  # allium:GPUI/UrlScheme
  # allium:GPUI/Reopen
  def test_urls_schemes_and_reopen_reach_ruby
    seen = []
    ask = -> { GPUI.desktop.register_url_scheme("my-app") { |error| seen << error } }
    trace("url", "reopen", on_open: ask, on_open_urls: ->(urls) { seen.concat(urls) }, on_system_event: ->(event) { seen << event })
    assert_equal ["app://early", nil, "app://late", :reopen], seen.sort_by { |item| ["app://early", nil, "app://late", :reopen].index(item) }
    assert_operator seen.index("app://early"), :<, seen.index("app://late")
  end

  # allium:GPUI/OpenUrls
  def test_url_exception_keeps_its_identity
    problem = IOError.new("bad url")
    assert_same problem, assert_raises(IOError) { trace("url", on_open_urls: ->(_) { raise problem }) }
  end

  # allium:GPUI/DockMenu
  def test_dock_command_runs_once_with_or_without_an_active_window
    calls = 0
    commands = GPUI::Commands.new.register(:create, shortcut: "cmd-n") { calls += 1 }
    commands.dock_menu { |menu| menu.item("New", :create) }
    trace("dock cmd-n", commands:)
    assert_equal 1, calls
    trace("activate", "dock cmd-n", commands:)
    assert_equal 2, calls
    trace("dock cmd-z", "activate", "dock cmd-z", commands:)
    assert_equal 2, calls
  end

  # allium:GPUI/StoreCredential
  # allium:GPUI/ReadCredential
  # allium:GPUI/DeleteCredential
  def test_credential_requests_are_answered
    seen = []
    ask = lambda do
      GPUI.desktop.store_credential("https://example.com", "ann", "p\0\xFF".b) { |error| seen << [:store, error] }
      GPUI.desktop.read_credential("https://example.com") { |found, error| seen << [:read, found, error] }
      GPUI.desktop.delete_credential("https://example.com") { |error| seen << [:delete, error] }
    end
    trace("open", on_open: ask)
    # GPUI's test platform stores nothing.
    assert_equal [[:delete, nil], [:read, nil, nil], [:store, nil]], seen.sort_by { |item| item.first.to_s }
  end

  # allium:GPUI/ReadCredential
  def test_native_credential_encoding
    assert_equal ["ann", "7000ff", nil], JSON.parse(GPUI.test_credential_reply("ann", "7000ff"))
  end

  # allium:GPUI/Appearance
  # allium:GPUI/WindowInfo
  def test_window_and_display_information
    seen = []
    ask = lambda do
      GPUI.desktop.window_info { |info| seen << info }
      GPUI.desktop.displays { |list| seen << list }
    end
    modes = []
    trace("open", on_open: ask, on_appearance: ->(mode) { modes << mode })
    info, displays = seen
    assert_equal [:light], modes
    assert_equal [:light, false, false], [info.appearance, info.fullscreen, info.maximized]
    assert_operator info.width, :>, 0
    assert_operator info.scale_factor, :>, 0
    # allium:GPUI/WindowPlacement
    bounds = [info.x, info.y, info.width, info.height]
    assert_equal [bounds, bounds, []], [info.restore, info.inner, info.tiled]
    assert_includes %i[server client], info.decorations
    assert_equal [0, true], [displays.first.index, displays.first.primary]
    assert_operator displays.first.width, :>, 0
    assert_includes displays.map(&:index), info.display
  end

  # allium:GPUI/QuitRequest
  def test_the_system_quit_question
    answers = [false, true]
    asked = -> { GPUI.desktop.document_path = "/mock/asked.txt" unless answers.first; answers.shift }
    assert_equal [false, true, "/mock/asked.txt", true], trace("ask quit", "wait", "open", "path", "ask quit", on_close_request: asked)
    problem = IOError.new("disk")
    caught = assert_raises(IOError) { trace("ask quit", "wait", on_close_request: -> { raise problem }) }
    assert_same problem, caught
  end

  # allium:GPUI/QuitRequest
  def test_appkit_asks_through_the_application_delegate
    skip "macOS only" unless RUBY_PLATFORM.include?("darwin")
    answers = [false, true]
    assert_equal [0, 1], trace("system quit", "wait", "system quit", on_close_request: -> { answers.shift })
  end

  # allium:GPUI/WindowPlacement
  def test_unknown_restore_bounds_are_nil
    seen = []
    trace("wait", "keys a", "open", on_open: -> { GPUI.desktop.toggle_fullscreen },
                                    on_keystroke: ->(_) { GPUI.desktop.window_info { |info| seen << info } }) { |ui| ui.text("x") }
    info = seen.fetch(0)
    assert info.fullscreen
    # The test window, like X11, forgets where it was.
    assert_nil info.restore
    assert_equal [info.x, info.y, info.width, info.height], info.inner
  end

  # allium:GPUI/CopyImage
  def test_icons_are_copied_as_png
    pasted = []
    icon = "P6 1 1 255\n\xFF\x00\x00".b
    _, reported = capture_subprocess_io do
      trace("open", on_open: lambda {
        GPUI.desktop.copy_image(icon)
        GPUI.desktop.paste_image { |image| pasted << image&.bytes }
        GPUI.desktop.copy_image("P6 broken".b)
        GPUI.desktop.paste_image { |image| pasted << image&.bytes }
      })
    end
    assert_equal ["\x89PNG".b] * 2, pasted.map { |bytes| bytes.byteslice(0, 4) }, "a damaged picture leaves the clipboard alone"
    assert_equal pasted[0], pasted[1]
    assert_includes reported, "GPUI copied image"
  end

  # allium:GPUI/FilePreview
  # allium:GPUI/WindowTabs
  def test_preview_and_tab_commands_reach_the_window
    commands = lambda do
      GPUI.desktop.preview_file("/mock/notes.txt")
      GPUI.desktop.merge_windows
      GPUI.desktop.move_tab_to_new_window
      GPUI.desktop.toggle_tab_overview
    end
    assert_equal ["/mock/notes.txt"], trace("preview", on_open: commands)
  end

  # allium:GPUI/WindowTabs
  def test_tab_group_reaches_the_native_options
    group = lambda do |features|
      JSON.parse(GPUI.test_window_options(GPUI::Session.new(features:) { |ui| ui.text("x") }.snapshot)).fetch("tab_group")
    end
    assert_equal "notes", group.call(GPUI::WindowFeatures.new(tab_group: "notes"))
    assert_nil group.call(GPUI::WindowFeatures.new)
  end

  # allium:GPUI/QuitNotice
  def test_quit_is_announced_while_the_window_exists
    seen = []
    trace("quit", on_system_event: ->(event) { seen << [event, GPUI.desktop.closed?] })
    assert_equal [[:quit, false]], seen
  end

  # allium:GPUI/Keystrokes
  def test_native_keystrokes_reach_ruby
    seen = []
    trace("keys cmd-k", "keys shift-a", on_keystroke: ->(event) { seen << [event.key, event.platform, event.shift] })
    assert_equal [["k", true, false], ["a", false, true]], seen
  end

  # allium:GPUI/Environment
  # allium:GPUI/SharedText
  # allium:GPUI/ApplicationControls
  def test_environment_and_shared_text
    seen = []
    ask = lambda do
      GPUI.desktop.copy("ordinary")
      GPUI.desktop.search_text = "needle"
      GPUI.desktop.copy_selection("words")
      GPUI.desktop.reduce_motion = true
      GPUI.desktop.cursor_hiding = :never
      GPUI.desktop.appearance = :dark
      GPUI.desktop.appearance = nil
      GPUI.desktop.dock_icon = true
      GPUI.desktop.environment { |here| seen << here }
      GPUI.desktop.search_text { |text| seen << text }
      GPUI.desktop.paste_selection { |text| seen << text }
      GPUI.desktop.paste { |text| seen << text }
    end
    trace("open", on_open: ask)
    here, search, selection, ordinary = seen
    assert here.reduce_motion
    assert_operator here.text_scale, :>, 0
    refute_empty here.keyboard_layout
    mac = RUBY_PLATFORM.include?("darwin")
    assert_equal [mac ? "needle" : nil, mac ? nil : "words", "ordinary"], [search, selection, ordinary]
  end

  # allium:GPUI/WindowControls
  def test_window_controls_are_accepted
    commands = lambda do
      GPUI.desktop.toggle_borderless_fullscreen
      GPUI.desktop.titlebar_double_click
      GPUI.desktop.titlebar_visible = true
      GPUI.desktop.traffic_lights(12, 14)
      GPUI.desktop.background = :transparent
      GPUI.desktop.start_resize(:left)
    end
    assert_equal [true], trace("open", on_open: commands)
    wire = JSON.generate(kind: :show_window_menu, x: 5, y: 6)
    assert_nil GPUI.send(:native_validate_commands, [wire])
  end

  # allium:GPUI/Visibility
  def test_native_visibility_reaches_ruby
    seen = []
    trace("cover", "cover", "uncover", on_visibility: ->(visible) { seen << visible })
    assert_equal [false, true], seen
  end

  # allium:GPUI/KeyIntercept
  def test_an_intercepted_key_reaches_neither_field_nor_observer
    text = GPUI.state("")
    offered = []
    observed = []
    intercept = lambda do |event|
      offered << event.key
      event.key == "b"
    end
    trace("keys tab", "keys a", "keys b", "keys c", on_key_intercept: intercept,
                                                    on_keystroke: ->(event) { observed << event.key }) { |ui| ui.input(text) }
    assert_equal %w[tab a b c], offered
    assert_equal "ac", text.value
    refute_includes observed, "b"
    assert_includes observed, "c"
  end

  # allium:GPUI/KeyIntercept
  def test_an_intercepted_key_runs_no_command
    text = GPUI.state("")
    blocked = false
    intercept = ->(event) { blocked && event.key == "backspace" }
    view = ->(ui) { ui.input(text) }
    trace("keys tab a b backspace", on_key_intercept: intercept, &view)
    assert_equal "a", text.value
    blocked = true
    text.value = ""
    trace("keys tab a b backspace", on_key_intercept: intercept, &view)
    assert_equal "ab", text.value
  end

  # allium:GPUI/KeyIntercept
  def test_keys_of_another_window_are_not_offered
    offered = []
    trace("elsewhere a", "keys b", on_key_intercept: ->(event) { offered << event.key; false })
    assert_equal ["b"], offered
  end

  # allium:GPUI/KeyIntercept
  def test_intercept_exception_keeps_its_identity
    problem = IOError.new("intercept failed")
    assert_same problem, assert_raises(IOError) { trace("keys a", on_key_intercept: ->(_) { raise problem }) }
  end

  # allium:GPUI/InputState
  def test_native_input_state
    seen = []
    ask = ->(_) { GPUI.desktop.input_state { |state| seen << state } }
    trace("point", "keys k", on_keystroke: ask)
    state = seen.fetch(0)
    assert_equal [7, 9, false, []], [state.x, state.y, state.dragging, state.pending_keys]
    assert state.keyboard
    assert_includes [true, false], state.capslock
  end

  # allium:GPUI/PlatformInfo
  # allium:GPUI/TextRendering
  # allium:GPUI/TabState
  def test_native_platform_information
    seen = []
    ask = lambda do
      GPUI.desktop.text_rendering = :grayscale
      GPUI.desktop.platform { |info| seen << info }
      GPUI.desktop.tabs { |titles| seen << titles }
    end
    trace("open", on_open: ask)
    info, titles = seen
    assert_equal RUBY_PLATFORM.include?("darwin") ? "macos" : "linux", info.os
    assert_equal [:grayscale, %i[fullscreen maximize minimize window_menu], nil], [info.text_rendering, info.window_controls.sort, info.gpu]
    assert_nil info.compositor
    assert_nil titles
  end

  # allium:GPUI/PointerCommands
  # allium:GPUI/TabState
  def test_pointer_and_tab_commands_are_accepted
    commands = lambda do
      GPUI.desktop.cancel_drag
      GPUI.desktop.input_region = [[0, 0, 10, 10]]
      GPUI.desktop.input_region = nil
      GPUI.desktop.tab_group = "notes"
      GPUI.desktop.tab_group = nil
    end
    assert_equal [true], trace("open", on_open: commands)
    # GPUI's test window cannot move.
    assert_nil GPUI.send(:native_validate_commands, [JSON.generate(kind: :start_move)])
  end

  # allium:GPUI/NewCredential
  def test_a_refused_replacement_states_the_reason
    seen = []
    trace("open", on_open: lambda {
      GPUI.desktop.store_credential("https://example.com", "ann", "x", replace: false) { |error| seen << error }
    })
    # GPUI's test platform has no such write, so nothing may be stored silently.
    assert_equal 1, seen.length
    assert_match(/support/, seen.first)
  end

  # allium:GPUI/MissingText
  def test_native_missing_text_reaches_ruby
    label = GPUI.state("x")
    seen = []
    trace("activate", "deactivate", "wait", on_activate: ->(active) { label.value = "x\u{10FFFF}" unless active },
                                            on_missing_text: ->(characters) { seen << characters }) { |ui| ui.text(label.value) }
    assert_equal [["\u{10FFFF}"]], seen
  end

  # allium:GPUI/LoadFont
  # allium:GPUI/LoadFontFailure
  # allium:GPUI/FontNames
  def test_native_font_loading
    seen = []
    replies = {}
    paths = []
    Dir.mktmpdir do |dir|
      good, bad = %w[good.ttf bad.ttf].map { |name| File.join(dir, name) }
      File.binwrite(good, font_file)
      File.binwrite(bad, "<html>")
      paths = [bad, dir, File.join(dir, "none.ttf"), good]
      trace("open", "open", on_open: lambda {
        paths.each do |path|
          GPUI.desktop.load_font(path) do |*result|
            replies[path] = result
            GPUI.desktop.font_names { |names| seen << names } if path == good
          end
        end
      })
    end
    names = seen.find { |one| one.first.is_a?(String) }
    refused, folder, missing, loaded = paths.map { |path| replies.fetch(path) }
    assert_equal [[], "expected a TrueType or OpenType font"], refused
    assert_equal [[], "expected a regular font file"], folder
    assert_empty missing.first
    refute_empty missing.last
    assert_equal [["Loaded"], nil], loaded
    assert_equal %w[Base Loaded], names
  end

  # allium:GPUI/LoadFontFailure
  def test_damaged_fonts_are_refused
    collection = ->(face) { "ttcf\0\1\0\0".b + [1, 16].pack("NN") + font_file(16).byteslice(0..face) }
    files = [font_file.byteslice(0..-2), font_file.byteslice(0, 6), "OTTO\0\0".b, collection.call(-2), "ttcf\0\1\0\0".b, collection.call(-1)]
    results = []
    Dir.mktmpdir do |dir|
      paths = files.each_with_index.map { |bytes, index| File.join(dir, "#{index}.ttf").tap { |path| File.binwrite(path, bytes) } }
      trace("open", "open", on_open: -> { paths.each_with_index { |path, index| GPUI.desktop.load_font(path) { |*result| results << [index, *result] } } })
    end
    reasons = results.sort.to_h { |index, _, reason| [index, reason] }
    damaged = "damaged or incomplete font file"
    assert_equal({ 0 => damaged, 1 => damaged, 2 => damaged, 3 => damaged, 4 => "damaged font collection", 5 => nil }, reasons)
  end

  # allium:GPUI/LoadFont
  # allium:GPUI/LoadFontFailure
  def test_several_files_load_together_or_not_at_all
    results = []
    Dir.mktmpdir do |dir|
      good, other, bad, pipe = %w[good.ttf other.ttf bad.ttf pipe.ttf].map { |name| File.join(dir, name) }
      [good, other].each { |path| File.binwrite(path, font_file) }
      File.binwrite(bad, "<html>")
      File.mkfifo(pipe)
      trace("open", "open", "open", on_open: lambda {
        GPUI.desktop.load_font(good, bad) do |*first|
          GPUI.desktop.load_font(good, pipe) do |*second|
            GPUI.desktop.load_font(good, other) { |*third| results.push(first, second, third) }
          end
        end
      })
    end
    assert_equal [[[], "bad.ttf: expected a TrueType or OpenType font"], [[], "pipe.ttf: expected a regular font file"], [["Loaded"], nil]], results
  end

  # allium:GPUI/LoadFont
  def test_text_on_screen_uses_a_font_loaded_later
    Dir.mktmpdir do |dir|
      path = File.join(dir, "good.ttf")
      File.binwrite(path, font_file)
      load = ->(_) { GPUI.desktop.load_font(path) { |_, _| } }
      widths = trace("activate", "bystander", "glyph", "bystander glyph", "keys l", "wait", "glyph", "bystander glyph", on_keystroke: load) { |ui| ui.text("x", size: 20, style: GPUI.style(font: "Loaded")) }
      assert_equal [20, 20, 12, 12], widths.map(&:round)
    end
  end

  # allium:GPUI/FontMetrics
  def test_every_name_of_a_font_is_known
    seen = []
    trace("open", on_open: lambda {
      ["Absent", ".ZedMono", "Lilex", "NanumGothic", "나눔고딕", "Absent"].each { |family| GPUI.desktop.font_metrics(family, size: 20) { |found| seen << found&.family } }
    })
    assert_equal [nil, ".ZedMono", "Lilex", "NanumGothic", "나눔고딕", nil], seen
  end

  # allium:GPUI/FontMetrics
  # allium:GPUI/MeasureText
  def test_native_font_metrics_and_measuring
    seen = []
    warmed = trace("wait", "warmed", on_open: lambda {
      # allium:GPUI/WarmFonts
      GPUI.desktop.warm_fonts("Lilex", "Absent", weight: :bold)
      GPUI.desktop.font_metrics("Lilex", size: 20) { |found| seen << found }
      GPUI.desktop.font_metrics("Absent", size: 20) { |found| seen << found }
      ["", "ab", "abcd"].each { |text| GPUI.desktop.measure_text(text, size: 20) { |size| seen << size } }
      GPUI.desktop.measure_text("ab", size: 40, font: "Base", weight: :bold) { |size| seen << size }
    })
    found, absent, empty, short, long, large = seen
    assert_equal ["Lilex", 20, 1000], [found.family, found.size, found.units_per_em]
    # GPUI's test font: ascent 1025, descent 275, cap height 698 and x height 516 of 1000 units.
    [[20.5, found.ascent], [5.5, found.descent], [13.96, found.cap_height], [10.32, found.x_height],
     [12, found.em_width], [12, found.digit_width]].each { |expected, actual| assert_in_delta expected, actual, 0.01 }
    assert_nil absent
    assert_includes warmed.first, 700, "bold is loaded before any text uses it"
    # allium:GPUI/GlyphBox
    # The baseline is 0 and up is positive: x, y, width, height.
    left, bottom, wide, tall = found.glyph_box
    assert_operator bottom, :<, 0
    assert_operator bottom + tall, :>, found.cap_height
    assert_operator wide, :>, 0
    assert_kind_of Float, left
    assert_equal [0, 24, 48, 48], [empty, short, long, large].map { |size| size.width.round }
    assert_in_delta 26, short.height, 0.01
  end

  # allium:GPUI/FocusEvents
  def test_focus_moves_are_reported_once
    seen = []
    fields = Array.new(3) { GPUI.state("") }
    view = lambda do |ui|
      ui.event_scope(key: :group, on_event: ->(event) { seen << event.kind }, focusable: true, bubble: %i[focus_in focus_out]) do |group|
        fields.first(2).each { |field| group.input(field) }
      end
      ui.input(fields.last)
    end
    # GPUI reports focus only in an active window: the scope, its two fields, the field outside, then back.
    trace("activate", "keys tab", "keys tab", "keys a", "keys tab", "keys b", &view)
    assert_equal %i[focus_in], seen
    assert_equal ["a", "b", ""], fields.map(&:value)
    seen.clear
    trace("activate", "keys tab", "keys tab", "keys tab", "keys tab", "keys shift-tab", "deactivate", &view)
    assert_equal %i[focus_in focus_out focus_in focus_out], seen
  end

  # allium:GPUI/FocusEvents
  def test_a_removed_scope_sends_no_focus_out
    seen = []
    shown = GPUI.state(true)
    view = lambda do |ui|
      if shown.value
        ui.event_scope(key: :one, on_event: ->(event) { seen << event.kind }, focusable: true, bubble: %i[focus_in focus_out]) { |area| area.text("x") }
      end
      ui.input(GPUI.state(""))
    end
    trace("activate", "keys tab", "keys q", "keys tab", on_keystroke: ->(event) { shown.value = false if event.key == "q" }, &view)
    assert_equal %i[focus_in], seen
  end

  # allium:GPUI/FocusEvents
  def test_focus_handlers_can_fail_or_change_state
    label = GPUI.state("before")
    build = ->(handler) { ->(ui) { ui.event_scope(key: :one, on_event: handler, focusable: true, bubble: [:focus_in]) { |area| area.text(label.value) } } }
    trace("activate", "keys tab", &build.call(->(event) { event.stop_propagation; label.value = "after" }))
    assert_equal "after", label.value
    problem = IOError.new("focus failed")
    assert_same problem, assert_raises(IOError) { trace("activate", "keys tab", &build.call(->(_) { raise problem })) }
  end

  # allium:GPUI/FocusEvents
  def test_unwanted_focus_events_stay_silent
    seen = []
    view = lambda do |ui|
      ui.event_scope(key: :one, on_event: ->(event) { seen << event.kind }, focusable: true, bubble: %i[focus_out]) { |area| area.text("x") }
      ui.input(GPUI.state(""))
    end
    trace("activate", "keys tab", "keys tab", &view)
    assert_equal %i[focus_out], seen
  end

  # allium:GPUI/OpeningOptions
  def test_opening_options_reach_the_native_options
    options = lambda do |**features|
      session = GPUI::Session.new(features: GPUI::WindowFeatures.new(**features)) { |ui| ui.text("x") }
      JSON.parse(GPUI.test_window_options(session.snapshot))
    end
    plain = options.call
    assert_equal [false, false, nil], plain.values_at("maximized", "display_p3", "lights")
    chosen = options.call(maximized: true, display_p3: true, traffic_lights: [12, 14], frame_rates: { inactive: 5, low_power: :display })
    assert_equal [true, true, [12, 14], 200, nil], chosen.values_at("maximized", "display_p3", "lights", "inactive", "low_power")
    assert_equal plain.fetch("thermal"), chosen.fetch("thermal"), "an unset rate keeps GPUI's default"
  end

  # allium:GPUI/ClipboardNote
  # allium:GPUI/SavedWindow
  # allium:GPUI/WindowDetails
  def test_clipboard_notes_and_window_details
    seen = []
    trace("open", on_open: lambda {
      GPUI.desktop.copy("text", metadata: "row 4")
      GPUI.desktop.paste_metadata { |note| seen << note }
      GPUI.desktop.copy("plain")
      GPUI.desktop.paste_metadata { |note| seen << note }
      GPUI.desktop.window_state { |state| seen << state }
      GPUI.desktop.window_info { |info| seen << [info.tab_bar, info.prompting, info.accessible] }
      GPUI.desktop.platform { |info| seen << [info.gpu_driver, info.software_rendering] }
    })
    # GPUI's test window has no native state to save.
    assert_equal ["row 4", nil, nil, [false, false, false], [nil, false]], seen
  end

  # allium:GPUI/ClientFrame
  # allium:GPUI/SavedWindow
  def test_client_frame_commands_are_accepted
    commands = lambda do
      GPUI.desktop.decorations = :client
      GPUI.desktop.client_inset = 8
      GPUI.desktop.client_corners = [1, 2, 3, 4]
      GPUI.desktop.exclusive_zone = -1
      GPUI.desktop.restore_window_state("saved")
    end
    assert_equal [true], trace("open", on_open: commands)
  end

  # allium:GPUI/PromptRoles
  def test_prompt_roles_keep_the_button_index
    answers = []
    ask = -> { GPUI.desktop.prompt("Save?", buttons: %w[Save Discard Back], default: 0, cancel: 2) { |index| answers << index } }
    trace("open", "answer Back", on_open: ask)
    trace("open", "answer Save", on_open: ask)
    assert_equal [2, 0], answers
    answers.clear
    # macOS shows the default button first; the reply still counts in the caller's order.
    ask = -> { GPUI.desktop.prompt("Delete?", buttons: %w[Cancel Delete Keep], default: 2, cancel: 0) { |index| answers << index } }
    %w[Cancel Delete Keep].each { |title| trace("open", "answer #{title}", on_open: ask) }
    assert_equal [0, 1, 2], answers
  end

  # allium:GPUI/KeyChords
  # allium:GPUI/WindowChanges
  def test_modified_keys_and_chords_run_their_action
    ran = []
    waiting = []
    bindings = { "ctrl-k ctrl-s" => "save", "ctrl-k o" => "open", "alt-p" => "print", "enter" => "confirm" }
    view = lambda do |ui|
      ui.event_scope(key: :one, focusable: true, bubble: [:action], bindings:, on_event: ->(event) { ran << event.action }) { |area| area.text("x") }
    end
    pending = ->(event) { GPUI.desktop.input_state { |state| waiting << state.pending_keys } if event == :pending_keys }
    run = ->(*keys) { ran.clear; trace("keys tab", *keys.map { |key| "keys #{key}" }, on_system_event: pending, &view); ran.dup }
    assert_equal [:save], run.call("ctrl-k", "ctrl-s")
    assert_equal [["ctrl-k"], []], waiting
    assert_equal [:open], run.call("ctrl-k", "o")
    assert_equal [:print, :confirm], run.call("alt-p", "enter")
    assert_empty run.call("p", "ctrl-enter", "ctrl-k", "x", "o"), "a broken chord starts over"
    assert_equal [:save], run.call("ctrl-k", "ctrl-k", "ctrl-s"), "the stroke that breaks a chord can start the next"
    ran.clear
    waiting.clear
    trace("keys tab", "keys ctrl-k", "wait", "keys o", on_system_event: pending, &view)
    assert_empty ran, "a chord expires"
    assert_equal [["ctrl-k"], []], waiting
  end

  # allium:GPUI/KeyChords
  def test_nested_scopes_keep_their_own_chords
    ran = []
    view = lambda do |ui|
      ui.event_scope(key: :outer, bubble: [:action], bindings: { "ctrl-k ctrl-s" => "save" }, on_event: ->(event) { ran << [:outer, event.action] }) do |outer|
        outer.event_scope(key: :inner, focusable: true, bubble: [:action], bindings: { "enter" => "confirm", "ctrl-k i" => "inside" },
                          on_event: ->(event) { ran << [:inner, event.action]; event.stop_propagation }) { |area| area.text("x") }
      end
    end
    # Both scopes wait after ctrl-k, and either can complete.
    trace("keys tab", "keys ctrl-k", "keys i", "keys enter", &view)
    assert_equal [%i[inner inside], %i[inner confirm]], ran
    ran.clear
    trace("keys tab", "keys ctrl-k", "keys ctrl-s", &view)
    # Actions start at the focus, so the inner handler hears the outer scope's action first.
    assert_equal [%i[inner save]], ran
    ran.clear
    only = lambda do |ui|
      ui.event_scope(key: :outer, bubble: [:action], bindings: { "ctrl-k ctrl-s" => "save" }, on_event: ->(event) { ran << event.action }) do |outer|
        outer.event_scope(key: :inner, focusable: true, bubble: [:exit], bindings: { "enter" => "confirm" }, on_event: ->(_) {}) { |area| area.text("x") }
      end
    end
    trace("keys tab", "keys ctrl-k", "keys ctrl-s", &only)
    assert_equal [:save], ran
  end

  # allium:GPUI/KeyChords
  def test_a_key_an_inner_scope_waits_on_runs_nothing_outside
    ran = []
    commands = GPUI::Commands.new.register(:window, shortcut: "ctrl-g") { ran << :window }
    view = lambda do |ui|
      ui.event_scope(key: :outer, bubble: [:action], bindings: { "ctrl-k ctrl-s" => "save", "ctrl-g" => "single" }, on_event: ->(event) { ran << event.action }) do |outer|
        outer.event_scope(key: :inner, focusable: true, bubble: [:exit], bindings: { "ctrl-g g" => "top" }, on_event: ->(_) {}) { |area| area.text("x") }
      end
    end
    trace("keys tab", "keys ctrl-g", commands:, &view)
    assert_empty ran, "the inner scope still waits for g"
    trace("keys tab", "keys ctrl-k", "keys ctrl-g", "keys ctrl-s", commands:, &view)
    assert_empty ran, "the strokes of the outer chord were not consecutive"
  end

  # allium:GPUI/KeyChords
  def test_a_pending_chord_does_not_take_typed_keys
    ran = []
    fields = [GPUI.state(""), GPUI.state("")]
    view = lambda do |ui|
      ui.event_scope(key: :one, bubble: [:action], bindings: { "s" => "save", "g g" => "top", "ctrl-k o" => "open" }, on_event: ->(event) { ran << event.action }) do |area|
        fields.each { |field| area.input(field) }
      end
    end
    trace("keys tab", "keys ctrl-k", "keys s", "keys g", "keys o", &view)
    assert_equal ["sgo", []], [fields.first.value, ran]
    trace("keys tab", "keys ctrl-k", "keys tab", "keys s", &view)
    assert_equal ["s", []], [fields.last.value, ran - [:next_control]]
  end

  # allium:GPUI/PromptRoles
  def test_only_a_named_default_moves_a_button
    assert_equal [0, 1], GPUI.test_button_order(2, nil, 0)
    assert_equal [0, 1, 2], GPUI.test_button_order(3, nil, 2)
    expected = RUBY_PLATFORM.include?("darwin") ? [2, 1, 0] : [0, 1, 2]
    assert_equal expected, GPUI.test_button_order(3, 2, 0)
  end

  # allium:GPUI/KeyChords
  def test_text_fields_keep_the_keys_they_type
    ran = []
    text = GPUI.state("")
    other = GPUI.state("")
    view = lambda do |ui|
      ui.event_scope(key: :one, bubble: [:action], bindings: { "s" => "save", "g g" => "top", "ctrl-k o" => "open" }, on_event: ->(event) { ran << event.action }) do |area|
        area.input(text)
        area.input(other)
      end
    end
    trace("keys tab", "keys s", "keys g", "keys g", &view)
    assert_equal ["sgg", []], [text.value, ran]
    trace("keys tab", "keys ctrl-k", "keys o", &view)
    assert_equal ["sgg", [:open]], [text.value, ran]
    ran.clear
    trace("keys tab", "keys ctrl-k", "keys tab", "keys o", &view)
    assert_equal ["o", []], [other.value, ran - [:next_control]], "a chord ends when the focus moves"
  end

  # allium:GPUI/FocusControl
  def test_focus_reaches_every_kind_of_control
    fields = Array.new(2) { GPUI.state("") }
    pressed = []
    keys = []
    target = nil
    view = lambda do |ui|
      fields.each_with_index { |field, index| ui.input(field, focus_key: [:one, :two][index]) }
      ui.button("Go", focus_key: :go) { pressed << :go }
      ui.interactive(on_key_down: ->(event) { keys << event.key }, focus_key: :surface) { |area| area.text("x") }
      ui.event_scope(key: :scope, focusable: true, bubble: [:key_down], on_event: ->(event) { keys << [:scope, event.key] }) { |area| area.text("y") }
    end
    run = ->(key, *steps) { target = key; trace("activate", "wait", *steps, on_open: -> { GPUI.desktop.focus(target) }, &view) }
    run.call(:two, "keys a")
    assert_equal ["", "a"], fields.map(&:value)
    run.call(:go, "press enter")
    assert_equal [:go], pressed
    run.call(:surface, "keys b")
    run.call(:scope, "keys c")
    assert_equal ["b", [:scope, "c"]], keys
  end

  # allium:GPUI/LazyFocus
  def test_focus_reaches_rows_and_container_queries
    fields = Array.new(3) { GPUI.state("") }
    view = lambda do |ui|
      ui.list(count: 2, height: 100) { |row, index| row.input(fields[index], focus_key: index) }
      ui.container_query(height: 60) { |box, _, _| box.input(fields[2], focus_key: :box) }
    end
    trace("activate", "wait", "keys a", on_open: -> { GPUI.desktop.focus(1) }, &view)
    trace("activate", "wait", "keys b", on_open: -> { GPUI.desktop.focus(:box) }, &view)
    assert_equal ["", "a", "b"], fields.map(&:value)
    # Asked for by a key while nothing else changes, and left again by the user.
    commands = GPUI::Commands.new.register(:jump, shortcut: "ctrl-j") { GPUI.desktop.focus(0) }
    trace("activate", "wait", "keys tab", "keys ctrl-j", "wait", "keys c", "keys tab", "keys d", "wait", "keys e", commands:, &view)
    assert_equal ["c", "ade", "b"], fields.map(&:value)
  end

  # allium:GPUI/FocusControl
  # allium:GPUI/Blur
  def test_focus_follows_a_control_added_by_the_same_callback_once
    shown = GPUI.state(false)
    first, second = GPUI.state(""), GPUI.state("")
    ran = []
    commands = GPUI::Commands.new.register(:find, shortcut: "ctrl-f") { shown.value = true; GPUI.desktop.focus(:search) }
                   .register(:leave, shortcut: "ctrl-l") { GPUI.desktop.blur }
                   .register(:ping, shortcut: "ctrl-p") { ran << :ping }
    view = lambda do |ui|
      ui.input(first, focus_key: :first)
      ui.input(second, focus_key: :search) if shown.value
    end
    trace("activate", "keys tab", "keys a", "keys ctrl-f", "wait", "keys b", "keys shift-tab", "keys c", "wait",
          "keys ctrl-l", "wait", "keys d", "keys ctrl-p", commands:, &view)
    # The user can leave the control again, and blur sends later keys nowhere.
    assert_equal ["ac", "b", [:ping]], [first.value, second.value, ran]
  end

  # allium:GPUI/QuitCommand
  def test_quit_closes_the_window_after_telling_it
    seen = []
    result = trace("settle", "open", "keys q", "wait", "open", on_keystroke: ->(_) { GPUI.desktop.quit }, on_system_event: ->(event) { seen << event },
                                                     on_close_request: -> { flunk "quit does not ask" })
    assert_equal [[true, false], [:quit]], [result, seen]
  end

  # allium:GPUI/QuitCommand
  def test_a_repeated_quit_is_announced_once
    seen = []
    trace("settle", "keys q", "wait", on_keystroke: ->(_) { 2.times { GPUI.desktop.quit } }, on_system_event: ->(event) { seen << event })
    assert_equal [:quit], seen
  end

  # allium:GPUI/QuitCommand
  def test_a_window_requested_during_quit_never_opens
    opened = []
    late = lambda do |event|
      GPUI.instance_variable_get(:@windows).window(on_open: -> { opened << event }) { |ui| ui.text("late") } if event == :quit
    end
    result = trace("settle", "keys q", "wait", "open", on_keystroke: ->(_) { GPUI.desktop.quit }, on_system_event: late)
    assert_equal [[false], []], [result, opened]
  end

  # allium:GPUI/QuitCommand
  def test_a_window_opened_with_a_quit_draws_nothing
    opened = []
    both = lambda do |_|
      GPUI.instance_variable_get(:@windows).window(on_open: -> { opened << :late }) do |ui|
        ui.list(count: 3) { |row, index| row.text(index.to_s) }
      end
      GPUI.desktop.quit
    end
    result = trace("settle", "keys q", "wait", "wait", "open", on_keystroke: both)
    assert_equal [[false], []], [result, opened]
  end

  # allium:GPUI/ClickEvents
  # allium:GPUI/TypedCharacter
  def test_keys_report_characters_and_keyboard_clicks
    clicks = []
    typed = []
    view = ->(ui) { ui.button("Save", focus_key: :save) { |click| clicks << click.keyboard } }
    trace("activate", "wait", "keys a", "press enter", on_open: -> { GPUI.desktop.focus(:save) },
                                                       on_keystroke: ->(event) { typed << [event.key, event.character, event.function] }, &view)
    assert_equal [true], clicks
    assert_equal ["a", "a", false], typed.first
  end

  # allium:GPUI/ClickPlace
  # allium:GPUI/WindowCursor
  def test_keyboard_clicks_name_their_key
    clicks = []
    view = ->(ui) { ui.button("Save", focus_key: :save) { |click| clicks << [click.key, click.x, click.y, click.first_focus] } }
    steps = ["activate", "wait", "press enter", "press space", "open"]
    assert_equal [true], trace(*steps, on_open: -> { GPUI.desktop.focus(:save); GPUI.desktop.window_cursor = :crosshair }, &view)
    assert_equal %i[enter space], clicks.map(&:first)
    # The button starts at the top left, so its bottom left corner is lower but no further right.
    x, y = clicks.first[1, 2]
    assert_operator y, :>, x + 10
    assert_equal [[x, y, false]], clicks.map { |click| click.drop(1) }.uniq
  end

  # allium:GPUI/CanvasImage
  def test_a_damaged_image_leaves_the_window_open
    bytes = GPUI.state("".b)
    view = lambda do |ui|
      ui.canvas(width: 20, height: 20) { |pen| bytes.value.empty? ? pen.rect(0, 0, 5, 5, fill: "#112233") : pen.image(0, 0, 5, 5, bytes.value) }
    end
    damaged = "GIF89a\x01\x00\x01\x00\x80\x00\x00;;".b
    _, reported = capture_subprocess_io do
      assert_equal [true], trace("keys q", "wait", "open", on_keystroke: ->(_) { bytes.value = damaged }, &view)
    end
    assert_includes reported, "GPUI canvas image"
  end

  # allium:GPUI/TypedCharacter
  def test_function_modifier_reaches_every_key_event
    seen = []
    view = lambda do |ui|
      ui.event_scope(key: :one, focusable: true, bubble: [:key_down], on_event: ->(event) { seen << [event.key, event.character, event.function] }) { |area| area.text("x") }
    end
    trace("activate", "keys tab", "keys fn-f5", "keys a", on_keystroke: ->(event) { seen << [:observed, event.key, event.function] }, &view)
    assert_includes seen, ["f5", nil, true]
    assert_includes seen, [:observed, "f5", true]
    assert_includes seen, ["a", "a", false]
  end

  # allium:GPUI/TypedCharacter
  def test_modifier_events_report_the_function_key
    seen = []
    view = lambda do |ui|
      ui.event_scope(key: :one, focusable: true, bubble: [:modifiers], on_event: ->(event) { seen << event.function }) { |area| area.text("x") }
    end
    trace("activate", "keys tab", "hold fn", &view)
    assert_equal [true], seen
  end

  # allium:GPUI/DisplayIdentity
  # allium:GPUI/BorderlessState
  # allium:GPUI/DragCursor
  def test_displays_borderless_state_and_drag_cursor
    seen = []
    trace("open", on_open: lambda {
      GPUI.desktop.drag_cursor = :drag_copy
      GPUI.desktop.displays { |displays| seen << displays.first.uuid }
      GPUI.desktop.window_info { |info| seen << info.borderless }
    })
    uuid, borderless = seen
    assert_match(/\A\h{8}(-\h{4}){3}-\h{12}\z/, uuid)
    assert_equal false, borderless
    options = lambda do |display|
      session = GPUI::Session.new(features: GPUI::WindowFeatures.new(display:)) { |ui| ui.text("x") }
      # Each test application has a display of its own, so let the driver fill in its uuid.
      JSON.parse(GPUI.test_window_options(session.snapshot))
    end
    assert options.call("ffffffff-ffff-ffff-ffff-ffffffffffff").fetch("display")
    error = assert_raises(RuntimeError, ArgumentError) { options.call("00000000-0000-0000-0000-000000000000") }
    assert_match(/00000000-0000-0000-0000-000000000000 is unavailable/, error.message)
  end

  # allium:GPUI/FocusControl
  def test_a_button_keeps_the_focus_while_it_is_disabled
    disabled = GPUI.state(false)
    clicks = 0
    view = ->(ui) { ui.button("Save", focus_key: :save, disabled: disabled.value) { clicks += 1 } }
    toggle = ->(event) { disabled.value = event.key == "x" if %w[x y].include?(event.key) }
    trace("activate", "wait", "keys x", "wait", "keys y", "wait", "press enter", on_open: -> { GPUI.desktop.focus(:save) }, on_keystroke: toggle, &view)
    assert_equal 1, clicks
  end

  # allium:GPUI/MenuChecks
  # allium:GPUI/EditItems
  def test_native_menus_show_marks_and_edit_roles
    commands = GPUI::Commands.new.register(:wrap) {}.register(:grid) {}
    commands.menu("View") { |menu| menu.item("Wrap", :wrap).item("Grid", :grid, checked: true).edit(:copy) }
    plain = [["Wrap", false, nil], ["Grid", true, nil], ["Copy", false, "copy"]]
    assert_equal [plain], trace("menus", commands:)
    toggle = -> { GPUI.desktop.check_command(:wrap, true); GPUI.desktop.check_command(:grid, false) }
    assert_equal [[["Wrap", true, nil], ["Grid", false, nil], ["Copy", false, "copy"]]], trace("menus", commands:, on_open: toggle)
    error = assert_raises(RuntimeError) { trace("menus", commands:, on_open: -> { GPUI.desktop.check_command(:absent, true) }) }
    assert_match(/absent/, error.message)
  end

  # allium:GPUI/EditItems
  def test_edit_items_have_roles_and_command_keys
    roles = %i[undo redo cut copy paste select_all]
    commands = GPUI::Commands.new
    commands.menu("Edit") { |menu| roles.each { |role| menu.edit(role) } }
    marks, keys = trace("menus", "menu keys", commands:)
    assert_equal roles.map(&:to_s), marks.map(&:last)
    assert_equal [true] * 6, keys
  end

  # allium:GPUI/EditItems
  def test_edit_items_act_on_the_focused_field
    text = GPUI.state("")
    commands = GPUI::Commands.new
    commands.menu("Edit") { |menu| %i[undo cut paste select_all].each { |role| menu.edit(role) } }
    view = ->(ui) { ui.input(text) }
    trace("activate", "keys tab", "keys a", "keys b", "menu Select All", "menu Cut", commands:, &view)
    assert_equal "", text.value
    trace("activate", "keys tab", "keys a", "keys b", "menu Select All", "menu Cut", "menu Paste", "menu Paste", commands:, &view)
    assert_equal "abab", text.value
  end

  # allium:GPUI/UnboundCommands
  # allium:GPUI/ShortcutKeys
  def test_function_keys_and_unbound_commands_run
    ran = []
    commands = GPUI::Commands.new.register(:reload, shortcut: "f5") { ran << :reload }.register(:settings, shortcut: "cmd-,") { ran << :settings }
    commands.register(:wrap) { ran << :wrap }
    trace("activate", "keys f5", "keys cmd-,", "keys w", "dock command:wrap", commands:)
    assert_equal %i[reload settings wrap], ran
  end

  # One empty table is enough for the checks the bridge makes itself.
  def font_file(offset = 0)
    "OTTO".b + [1, 0, 0, 0].pack("n4") + ["cmap", 0, 28 + offset, 4].pack("a4N3") + "\0\0\0\0".b
  end

  def test_unknown_command_fields_are_rejected
    assert_raises(ArgumentError) { GPUI.send(:native_validate_commands, [JSON.generate(kind: :copy_image)]) }
    assert_raises(ArgumentError) { GPUI.send(:native_validate_commands, [JSON.generate(kind: :edited)]) }
    assert_raises(ArgumentError) { GPUI.send(:native_validate_commands, [JSON.generate(kind: :open_path)]) }
  end
end
