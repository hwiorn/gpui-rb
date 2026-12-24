# frozen_string_literal: true

require "gpui"

# Try every system service by hand. Opened links need an application bundle.

link = "gpui-services://hello"
site = "https://services.gpui.example"
wrapped = GPUI.style(wrap: true)

# A 96x96 gradient as an uncompressed bitmap.
pixels = Array.new(96) { |y| Array.new(96) { |x| [160, y * 2, x * 2].pack("C3") }.join }.join
sample = "BM" + [54 + pixels.bytesize, 0, 54, 40, 96, 96, 1, 24, 0, pixels.bytesize, 0, 0, 0, 0].pack("V6v2V6") + pixels

opened = 0

GPUI.windows(app_id: "org.example.gpui.services", app_name: "Service check") do |app|
  open_window = lambda do
    number = opened += 1
    lines = GPUI.state(["Results appear here, newest first."])
    picture = GPUI.state(sample)
    unsaved = GPUI.state(false)
    watching = GPUI.state(false)
    blocking = GPUI.state(false)
    typed = GPUI.state("")
    show = ->(text) { lines.value = [text, *lines.value].first(6) }
    outcome = ->(done) { ->(error) { show.call(error ? "Failed: #{error}" : done) } }

    commands = GPUI::Commands.new.register(:note, shortcut: "cmd-shift-n") { show.call("Dock command in window #{number}") }
    commands.dock_menu { |menu| menu.item("Write a line", :note) }

    ask_to_close = lambda do
      if unsaved.value
        GPUI.desktop.prompt("Close without saving?", buttons: %w[Keep Close]) { |answer| GPUI.desktop.close if answer == 1 }
      end
      !unsaved.value
    end

    app.window(
      title: "Service check #{number}", size: [820, 900], commands:, features: GPUI::WindowFeatures.new(tab_group: "services"),
      on_open_urls: ->(urls) { show.call("Opened #{urls.join(", ")}") },
      on_system_event: ->(event) { show.call("System event: #{event}") },
      on_keystroke: ->(event) { show.call("Key #{event.key}") if watching.value },
      on_key_intercept: lambda do |event|
        blocked = blocking.value && event.key == "x"
        show.call("Consumed x") if blocked
        blocked
      end,
      on_visibility: ->(visible) { show.call(visible ? "Window visible" : "Window covered") },
      on_missing_text: ->(characters) { show.call("No font for #{characters.join.codepoints.map { |code| format("U+%04X", code) }.join(" ")}") },
      on_appearance: ->(mode) { show.call("Appearance: #{mode}") },
      on_activate: ->(active) { show.call(active ? "Window active" : "Window inactive") },
      on_close_request: ask_to_close
    ) do |ui|
      ui.text("Results", weight: :bold)
      lines.value.each { |line| ui.text(line) }
      ui.scroll(height: 640) do |page|
        page.text("Clipboard", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("Copy picture") { GPUI.desktop.copy_image(sample); show.call("Copied. Paste it in another program.") }
          row.button("Paste picture") do
            GPUI.desktop.paste_image do |image|
              picture.value = image.bytes if image
              show.call(image ? "Pasted a picture" : "No picture in the clipboard")
            end
          end
          row.button("Paste files") { GPUI.desktop.paste_paths { |paths| show.call(paths ? paths.join(", ") : "No copied files") } }
          row.button("Share search text") { GPUI.desktop.search_text = "needle"; show.call("Press cmd-g in another program.") }
          row.button("Read search text") { GPUI.desktop.search_text { |text| show.call(text ? "Search text: #{text}" : "No search text") } }
          row.button("Copy selection") { GPUI.desktop.copy_selection("selected"); show.call("On Linux, middle-click in another program.") }
          row.button("Paste selection") { GPUI.desktop.paste_selection { |text| show.call(text ? "Selection: #{text}" : "No selection") } }
        end
        page.image_bytes(picture.value, style: GPUI.style(width: 72, height: 72))

        page.text("Keychain", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("Store secret") { GPUI.desktop.store_credential(site, "tester", "test-secret", &outcome.call("Stored")) }
          row.button("Store if absent") { GPUI.desktop.store_credential(site, "tester", "test-secret", replace: false, &outcome.call("Stored")) }
          row.button("Read secret") do
            GPUI.desktop.read_credential(site) do |found, error|
              show.call(error ? "Failed: #{error}" : found ? "Found #{found.username}, #{found.secret.bytesize} bytes" : "Nothing stored")
            end
          end
          row.button("Delete secret") { GPUI.desktop.delete_credential(site, &outcome.call("Deleted")) }
        end

        page.text("Power and links", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("Stay awake") { GPUI.desktop.prevent_sleep("Service check") { |ok| show.call(ok ? "Staying awake" : "Refused") } }
          row.button("Allow sleep") { GPUI.desktop.allow_sleep; show.call("Idle sleep allowed") }
          row.button("System status") { GPUI.desktop.system_status { |now| show.call("Power #{now.power_mode}, thermal #{now.thermal_state}") } }
          row.button("Register links") { GPUI.desktop.register_url_scheme("gpui-services", &outcome.call("Registered")) }
          row.button("Copy link command") { GPUI.desktop.copy("open #{link}"); show.call("Needs an application bundle: quit, then paste the command in Terminal.") }
        end

        page.text("Appearance and window", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("Dark") { GPUI.desktop.appearance = :dark }
          row.button("Light") { GPUI.desktop.appearance = :light }
          row.button("Follow system") { GPUI.desktop.appearance = nil }
          row.button("Window info") do
            GPUI.desktop.window_info { |info| show.call("#{info.width}x#{info.height} at #{info.x},#{info.y}, scale #{info.scale_factor}") }
          end
          row.button("Displays") { GPUI.desktop.displays { |all| show.call("#{all.size} displays, first #{all.first&.width}x#{all.first&.height}") } }
          row.button("Environment") { GPUI.desktop.environment { |here| show.call("Keyboard #{here.keyboard_name}, text scale #{here.text_scale}, reduced motion #{here.reduce_motion}") } }
          row.button(unsaved.value ? "Mark saved" : "Mark unsaved") do
            unsaved.value = !unsaved.value
            GPUI.desktop.edited = unsaved.value
          end
        end

        page.text("Input and platform", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("Input state") do
            GPUI.desktop.input_state { |now| show.call("Pointer #{now.x},#{now.y}, shift #{now.shift}, caps lock #{now.capslock}") }
          end
          row.button("Platform") do
            GPUI.desktop.platform { |info| show.call("#{info.os} #{info.compositor}, text #{info.text_rendering}, overlay scrollbars #{info.auto_hide_scrollbars}") }
          end
          row.button(blocking.value ? "Allow x" : "Block x") { blocking.value = !blocking.value }
          row.button("Grayscale text") { GPUI.desktop.text_rendering = :grayscale }
          row.button("Default text") { GPUI.desktop.text_rendering = :platform_default }
          row.button("Tab titles") { GPUI.desktop.tabs { |titles| show.call(titles ? "Tabs: #{titles.join(", ")}" : "No tabs") } }
        end

        page.text("Tabs and panels", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("New window") { open_window.call }
          row.button("Merge tabs") { GPUI.desktop.merge_windows }
          row.button("Split tab") { GPUI.desktop.move_tab_to_new_window }
          row.button("Tab overview") { GPUI.desktop.toggle_tab_overview }
          row.button("Preview this file") { GPUI.desktop.preview_file(__FILE__) }
          row.button("Symbols") { GPUI.desktop.show_character_palette }
          row.button("Bell") { GPUI.desktop.bell }
          row.button("Attention in 3 s") { GPUI.tasks.after(3) { GPUI.desktop.request_attention } }
        end

        page.text("Application", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button(watching.value ? "Ignore keys" : "Watch keys") { watching.value = !watching.value }
          row.button("Reduce motion") { GPUI.desktop.reduce_motion = true }
          row.button("Allow motion") { GPUI.desktop.reduce_motion = false }
          row.button("Hide pointer while typing") { GPUI.desktop.cursor_hiding = :typing }
          row.button("Keep pointer") { GPUI.desktop.cursor_hiding = :never }
          row.button("Hide dock icon") { GPUI.desktop.dock_icon = false }
          row.button("Show dock icon") { GPUI.desktop.dock_icon = true }
          if GPUI::WindowFeatures.temporary_hide?
            row.button("Hide other applications") { GPUI.desktop.hide_other_applications }
            row.button("Show other applications") { GPUI.desktop.show_other_applications }
          end
        end

        page.input(typed, placeholder: "Type here to hide the pointer")

        page.text("Window controls", weight: :bold)
        page.row(gap: 8, style: wrapped) do |row|
          row.button("Borderless fullscreen") { GPUI.desktop.toggle_borderless_fullscreen }
          row.button("Titlebar double click") { GPUI.desktop.titlebar_double_click }
          row.button("Hide titlebar") { GPUI.desktop.titlebar_visible = false }
          row.button("Show titlebar") { GPUI.desktop.titlebar_visible = true }
          row.button("Move traffic lights") { GPUI.desktop.traffic_lights(24, 12) }
          row.button("Blurred background") { GPUI.desktop.background = :blurred }
          row.button("Opaque background") { GPUI.desktop.background = :opaque }
          row.button("Resize from corner") { GPUI.desktop.start_resize(:bottom_right) }
          row.button("Window menu") { GPUI.desktop.show_window_menu(20, 20) }
        end
      end
    end
  end
  open_window.call
end
