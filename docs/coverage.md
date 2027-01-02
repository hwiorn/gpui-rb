# GPUI 0.3 → Ruby coverage

This is a capability map. The [API map](api-map.md) decides every public GPUI item, including what Ruby does not offer and why. Reference:
[GPUI 0.3.0](https://docs.rs/gpui/0.3.0/gpui/). Public signatures live in sig/.
Use the [element matrix](elements.md) for every upstream element module and its
limits, and the [example catalog](../examples/CATALOG.md) for runnable ports.

| Capability | Ruby entry point | Verification boundary |
| --- | --- | --- |
| Window lifecycle | run, app, windows, size, resizable, fullscreen, on_resize, on_activate, on_close_request, on_system_event, on_open_urls, on_appearance, on_keystroke, on_key_intercept, on_visibility, on_missing_text | Declare windows up front or add one from a callback in the same group. Initial and changed viewport sizes in logical pixels; bounds observer exercised in memory. Report activation changes and let a callback refuse a user's close; desktop.close does not ask. Cmd-Q, the Dock and logging out ask every window on macOS until one refuses; desktop.quit does not ask |
| Layers | anchored, deferred | Attach a popup to a point or rectangle, constrain it to the window and dismiss outside presses. One child per layer |
| Layout | div, row, column, center, grid, scroll, ScrollHandle, split, viewport, container_query | Native grid tracks, spans and signed grid lines, percentage sizes, outer margins, flex basis and shrink, axis locking, native scroll anchors, viewport reports, independent child prepaint order and fractional container sizes. Use a unique handle per mounted viewport. |
| Appearance | Theme, Style, fade, with_animation, with_animations, with_spring | Element gradients, slash/checkerboard patterns, alpha colors, shadows, hover refinements and inherited text metrics. Use tracks or render live frames. A one-time child transform and the per-frame style map have different lifetimes. Callable easing sees normalized progress. |
| Style details | Style cursor, padding_left.., border_width_left.., radius_top_left.., border_style, position, aspect_ratio, align_self, align_content, gap_x, gap_y, reverse, overflow_x, overflow_y, scrollbar_width, visible, weight, italic, font_features, font_fallbacks, text_background, decoration_color, decoration_style, decoration_width | One side or corner overrides the general option. Margins and insets take percentages or :auto; padding takes percentages. truncate: also takes :start and :middle, wrap: also takes :reverse. Side border widths need border: in the same style, and unnamed sides then have none unless border_width: is given, also inside hover. A later general value does not replace an earlier side when styles merge. reverse acts on rows, columns and div, not on scroll areas or inside hover. Images, canvas, video and untinted SVG always clip their content. Active dock tabs stay bold. The :default and :runs modes of rich text use the paragraph's own style, not one inherited from an enclosing element. Decoration details need decoration: in the same style; a strikethrough cannot be wavy. Compared with the style GPUI serializes; the shapes, glyphs and pointers drawn on a real screen are not exercised |
| Fonts | desktop.load_font, font_names, font_metrics, measure_text | Load up to 64 trusted TrueType or OpenType files of up to 128 MiB each, all or none; they stay until the application ends. Files load in the background, so use, list or measure a font only after the reply. The reply lists families that were new, so another weight of a known family gives an empty list. Files whose tables lie outside the file are refused; other damage can load nothing without an error on Linux, and on macOS files before a damaged one in the same call can stay loaded. On macOS, load all files of a family in one call before any style names it, because GPUI keeps the faces it found first, and only the first face of a collection loads. A font without the letter m, such as an icon font, is listed but GPUI does not use it. measure_text defaults to the system font, not the window's style. On Linux, another name of one of GPUI's own fallback fonts can report nil metrics. Metrics are nil for an unknown family. Real font files are not exercised in memory |
| Drawing and event details | Drawing cap:, join:, miter_limit:, fill_rule:; PointerEvent and RoutedEvent click_count, first_mouse, stage; event_scope focus_in, focus_out; Style grid_column_min, grid_row_min | Overlapping contours stay empty unless fill_rule: is :non_zero. click_count is 0 for events without a button press. first_mouse covers the left button on macOS, is estimated on Wayland and is always false on Windows and X11. A plain mouse wheel, and every device on Linux, always reports the :moved stage. Focus events need a focusable scope and are silent for moves between its children; deactivating the window also takes focus away. A scope removed while it has focus sends no focus_out, so clean up where you remove it. Minimum track sizes apply to declared columns and rows only |
| Window options and state | WindowFeatures maximized, display_p3, traffic_lights, frame_rates; desktop.window_state, restore_window_state, decorations=, client_inset=, client_corners=, exclusive_zone=, prompt default: and cancel:, copy metadata:, paste_metadata; on_system_event :window_display, :button_layout, :pending_keys; Commands#shortcuts, Menu#services | Saved state is macOS only, nil in full screen, and must come from this application. The exclusive zone acts on Wayland; decorations and the client frame on Linux. Prompt roles act on macOS, where the default button appears first and answers Return; on Linux a prompt takes clicks only. Wide color, window button positions and Services act on macOS. Metadata is not visible to other programs in a documented form. The saved state, client frame, Services menu and frame limits are not exercised in memory |
| Web pages | WebView, web_view, WebCookie | macOS only, through WKWebView; other hosts show a notice and report the reason. http and https addresses or 1 MiB of HTML, history, status, scripts and JSON messages, navigation decisions, HTTP-only cookies, alerts and file choices. Named profiles keep site data between runs on macOS 14 or later. No downloads, prompt(), camera or microphone |
| Key bindings in scopes | event_scope bindings: | One to four strokes with ctrl-, alt-, shift- and cmd-, such as "ctrl-k ctrl-s" or "cmd-,". Name the character a shifted digit or symbol key produces, such as "?". A chord expires after one second; on_system_event reports :pending_keys and desktop.input_state lists them. A binding that would hide a longer one is rejected. Moving the focus ends a chord, and each nested scope follows its own. While an inner scope waits, outer scopes record the key but run nothing. A focused text field, read-only ones included, keeps the plain keys it types unless they continue a chord and handles its own shortcuts, such as ctrl-c, first |
| Application flow | desktop.focus, blur, quit; windows on_reopen:; interactive capture: | Focus goes to an input, button, key-handling surface or focusable scope by its key at the next draw, also to one the same callback adds. A list row must be drawn within a second, so scroll to it in the same callback. Quit sends :quit, closes every window without asking and returns from GPUI.run. on_reopen keeps the application alive without windows on macOS only; menu commands need a window, so none run meanwhile. A capturing surface hears moves and the release beyond its edge while it holds the press. The real dock and a real quit are not exercised in memory |
| Menu details | Commands#register without shortcut:, Menu#item checked:, Menu#edit, desktop.check_command | A shortcut is a function key, or cmd or ctrl with one key; plain keys that type text are rejected. Write the character a shifted digit or symbol key produces, such as cmd-!, because cmd-shift-1 never arrives. Check marks belong to the application, not one window, and checking a command without a menu item is an error. Edit items act on the focused text field. The native menu bar and dock are not exercised on a real screen |
| Canvas and input details | Drawing#image, clip; ClickEvent; KeyEvent character, function; DisplayInfo uuid; desktop.drag_cursor=; WindowInfo borderless | A canvas image is stretched to its box and shows its first frame. Images that measured canvases, lazy rows and container queries drew recently stay decoded; others share a 64 MiB cache. An unknown format raises; a damaged image or a side above 16384 pixels or a picture above 64 MiB decoded, about 16.7 million pixels, draws nothing and is reported on stderr. Clips are rectangles and nest up to 16 deep. A button or div block that requires an argument receives the click; commands and menus count as one plain click. KeyEvent#deconstruct lists character and function last, so array patterns need nine elements. The fn key and borderless fullscreen are macOS features. Display identifiers are nil on X11; on Wayland they name the output, and only layer shell windows open on a chosen display. The drag cursor and a real second display are not exercised in memory |
| Canvas painting | Drawing#rect border_width:, border_color:, border_style:; Drawing#svg, underline, layer; Drawing#text decoration: | A border lies inside its box and can differ on each side. Canvas SVG accepts the same inline source as svg_data and paints its silhouette in one color; use ui.svg for its own colors. A decorated label takes the text color unless decoration_color: is set. A layer paints above the earlier shapes as one batch, by kind instead of call order: shadows, boxes, paths, underlines, then text, SVG and images. Use it for shapes that do not overlap. Layers and clips together nest up to 16 deep. Pixels are not compared in memory |
| Linux windows | WindowFeatures layer_shell:, icon: | Layer, edges, margin, reserved space, keyboard mode and namespace of a Wayland layer shell window; compositors without the protocol, such as GNOME, refuse the window. Only X11 shows the icon; a damaged one is an error on Linux and is not read elsewhere |
| Click, window and image details | ClickEvent x, y, key, first_focus; desktop.window_cursor=; WindowInfo restore, inner, decorations, tiled; Style italic: :oblique; FontMetrics glyph_box; desktop.warm_fonts; TIFF, ICO and PNM images | A click from a key is placed at the bottom left corner of its element; commands and menus have no place. first_focus is known on macOS, estimated on Wayland and always false on Windows and X11. The window cursor wins over every element until it is nil, and its effect is not asserted in memory. restore is nil for a maximized window on macOS and for maximized or fullscreen windows on X11, because the system does not tell. ICO and PNM are copied as PNG. decorations can be :client and tiled can name edges on Linux only; neither is exercised there yet. A font without an oblique face falls back to what the system matches. An ICO file shows the image the decoder prefers, and a TIFF its first page |
| State | state, computed, batch, component, memoized | Cached Ruby subtree; click updates transfer changed top-level children; structural changes replace the frame |
| Lazy content | list, ListState, uniform_list, UniformListScrollHandle | Use item_key for model identity. Variable rows have focus handles, range observations, full measurement, tail following and scrollbar gestures. Uniform rows can measure a sample, flip and layer interactive controls. Queries and list rows can nest measured lists and scroll areas. Transient paint layers cannot own a viewport. |
| Window options | WindowFeatures, native_view | Placement, titlebars, window kinds and Wayland layer shell where supported; temporary hidden startup (focusable normal windows on macOS); macOS text and offline embedded web views, text fallback elsewhere |
| Data | TableModel, table, virtual_table, Tree, tree, virtual_tree | Virtual tables support per-column alignment, fixed or flexible widths and bound keyboard selection. The virtual tree indexes supplied siblings, loads branches on expansion and renders requested ranges only |
| Images | image_cache, ImageProvider, ImageRegistry, ImageStore, GalleryCache, image, img, image_bytes, image_content, cached_image, gif, surface | Resolve files or up to 4 MiB of encoded bytes. Cache snapshots can own BGRA pixels. Loading and fallback views can include controls. Packed or strided NV12 uses CoreVideo in native macOS windows and a converted image elsewhere, including TestPlatform. PixelBuffer#with_native retains one frame for the block on the current thread. |
| Graphics | canvas, measured_canvas, custom_element, svg, svg_data, vector_image, sprite | Prepaint, style observations, reusable quadratic, cubic and arc paths, dashes, opacity and bounded aligned text. File, named or inline SVG with preset and live per-channel easing. No GPU pointers or dynamic shader loading. |
| Media | video | Trusted local MP4/MOV only. Silent 320×180, 10 fps preview with play/pause and loop. Requires FFmpeg with the fd protocol on PATH for playback; no decoder starts on inspect |
| Interaction | event_scope, Commands, menu, button, tab_group, Accessibility.node, accessible, tooltip | Capture/bubble, focus contexts, named payloads, interactive hints and typed accessibility requests for real or synthetic children. Screen-reader delivery and window gestures depend on the host. |
| Forms | slider, Picker, picker, Calendar, date_picker | Positive integer steps, or decimal ones with a Float state, with inclusive bounds; searchable local choices with virtualized results; Gregorian YYYY-MM-DD selection with an independently browsable, bounded month |
| Validation | Form, Field, field | Reactive string fields, required and custom messages, submit/reset/load, multiline values, keyboard submission. The app owns domain validation |
| Local projects | History, JsonStore | Bounded undo/redo, stale-revision rejection, explicit versioned JSON read/write, conflict checks and same-directory replacement. Not a database or network sync service |
| Custom controls | interactive | Nested buttons and inputs retain their actions. When surfaces nest, the innermost one with a press or release handler owns the whole gesture, so a release-only inner surface also keeps the press from its parent. Give surfaces built in a loop or by a shared helper a focus_key if their order or content block can change while a button is held. Surface-relative press, release, movement, pressure and wheel, with modifiers. Optional focused key down/up except Tab. An optional on_release_out finishes a matching press once in the same window; coordinates may be negative. Moves outside the surface arrive only with capture: true |
| Editing | input, rich_text, interactive_text, Document | Whole-grapheme link callbacks. Read-only and editable modes, 100 undo steps, soft wrap, line numbers, 1–100 visible lines, line/column jumps, bidirectional grapheme search and replacement. Inline highlights must reproduce the source within 4,096 spans and 256 KiB. Explicit UTF-8 import and create-only export up to 1 MiB |
| Applications | Navigation, DataGrid, ChartViewport, line_plot, candlestick_plot | Revision-guarded history, atomic row changes, stable multi-column sorting and filtering, bounded numeric charts with zoomable history and cursor overlays. See [templates](studio.md) |
| Drag | dock, draggable, drop_target, file_drop | UTF-8 strings or typed DragPayload records, between windows of the application on the same display of macOS and X11, where the front window receives them; Wayland does not tell where windows are, and on Windows overlapping windows are not told apart. A drag with export files becomes a system file drag when it leaves its window, so other windows receive paths. Drop predicates, drag geometry and styled previews are supported. File paths may be explicitly exported. Incoming paths are not read automatically. |
| Window services | desktop | Title, activate, resize (1–65,535 logical pixels per axis), maximize, minimize, fullscreen toggle and close; temporarily hide the app for three seconds on macOS; clipboard text, encoded images and copied file paths, file and save pickers, prompts, reveal paths and HTTP(S) URLs. Open a trusted path with its default application, request attention and ring the bell. Unsaved-change marks, document paths and recent documents take effect on macOS and are ignored elsewhere. On Linux, copied images stay inside this application and copied files are not reported. Windows clipboard content is unverified |
| System state | desktop.prevent_sleep, allow_sleep, system_status, on_system_event | Hold off idle sleep per window; query power mode and thermal state; hear sleep, wake and thermal changes. Thermal state is macOS only. Power mode changes are not announced. The test platform cannot generate sleep, wake or thermal events, so check their delivery on a real machine |
| URLs | on_open_urls, desktop.register_url_scheme, on_system_event | macOS only: GPUI 0.3.0 never reports opened URLs or reopen on Linux and Windows. Up to 256 URLs wait for the first window that handles them. Registration needs an installed application bundle. :reopen arrives only without a visible window. The operating system's delivery is not exercised in memory |
| Dock menu | Commands#dock_menu | Runs registered commands in the active window, or in the front window while the application is inactive. Ignored on Linux. The real dock is not exercised in memory |
| Credentials | desktop.store_credential, read_credential, delete_credential, Credential | One secret of up to 64 KiB per URL in the system keychain; use a URL unique to the application, because macOS can replace another program's item for the same server. Windows accepts less. Failures, including denied access, are passed to the block. Secrets are hidden from inspect but stay in Ruby memory until collected. No real keychain is exercised by tests |
| Window information | on_appearance, desktop.window_info, displays | Light or dark at opening and on change; position, size, scale and state of the window; bounds of every display. Only the opening appearance report is exercised in memory |
| macOS extras | desktop.preview_file, show_character_palette, merge_windows, move_tab_to_new_window, toggle_tab_overview, WindowFeatures tab_group | Quick Look, emoji and symbols, native window tabs. Ignored elsewhere. The real panels and tabs are not exercised in memory |
| Application controls | on_keystroke, on_system_event, desktop.environment, search_text, copy_selection, paste_selection, reduce_motion=, cursor_hiding=, appearance=, dock_icon=, hide_other_applications, show_other_applications | Observe resolved keys of a window; hear quit, keyboard layout, display and text scale changes. The reduced motion value is the application's own, not the system setting. Observed keys include text typed into fields, but not keys a raw handler consumed. The quit notice reaches every window, cannot stop the application and queued commands may not run after it. Search text, forced appearance, the dock icon and other applications are macOS only; the selection and text scale are Linux only. Restarting the application and screen capture are not bound |
| Window controls | desktop.toggle_borderless_fullscreen, titlebar_double_click, titlebar_visible=, traffic_lights, background=, start_resize, show_window_menu | The titlebar commands and borderless fullscreen are macOS only. Edge resize and the window menu act on Linux only and are unverified |
| Input control | on_key_intercept, on_visibility, desktop.input_state, cancel_drag, start_move, input_region= | A consumed key reaches no field, command or on_keystroke, but raw handlers still receive its release. A macOS input method takes the keys it composes before the handler sees them. Visibility reports changes only. On macOS, hovered means the window is active. start_move works on macOS and Linux and runs just after the handler returns, so call it from a press; the effect of a release in between is unverified. input_region acts on Wayland only. Moving a window, the input region and cancelling a live drag are not exercised in memory |
| Platform and text | desktop.platform, text_rendering=, on_missing_text, tabs, tab_group=, store_credential replace: | Window buttons, compositor and GPU name are reported on Linux only. Text rendering applies to the whole application; macOS always uses grayscale and ignores it. Missing characters are reported on Linux only, usually once each, and can be dropped under load. Tab titles, changing the tab group and refusing replacement are macOS only; tabs is nil elsewhere and for a window without a tab group. tab_group= does not join windows that are already open, and nil turns automatic tabs off for the whole application. A refused replacement elsewhere reports an error without storing. The real keychain, tabs and font fallback are not exercised in memory |
| Notifications | desktop.notify, system_notification, dismiss_notification | In-app notice or explicit OS request. Delivery, permissions and actions depend on OS support and application identity |
| Scheduling | on_open, tasks.after, every, async, animate | Main-thread completion, cancellation, coalesced timers and explicit numeric easing. Ruby workers, not process isolation |
| Marks and details | examples/marks.rb | Shows canvas marks, a PNM image, oblique text, click details, the window cursor and window placement by hand; opening it is not part of the automated checks |
| Service check | examples/services.rb | Exercises every system service by hand; opening it is not part of the automated checks |
| Tooling | CLI, RBS, validate, Testing::Driver | Eleven typed starters, 51 example ports, 13 binding demonstrations and operation lookup. Use --inspect to capture initial frames without opening windows. |

Dock tabs support local reordering and transfer between panes. Multi-window
sessions are independently routed. See [native gem builds](release.md).

## Working with a native frame

- Keep `ScrollHandle`, `ListState`, `UniformListScrollHandle` and `ImageStore`
  outside the render block. A live handle belongs to one control in one window.
  Its measurements can be unavailable before drawing or after detachment.
- `custom_element` is a native leaf. Read `ComputedStyle` and bounds; return a
  positive `[width, height]` or `nil` from the layout callback. Prepaint can
  return an owned Ruby value for paint. Do not mutate state in computed layout
  or drawing blocks. An `on_children_prepainted:` observer may publish changed
  geometry for the next redraw. Compare the old and new value first.
- `text_layout` and `rich_text_layout` take UTF-8 byte offsets at grapheme boundaries and points in
  window coordinates. The returned `TextMetrics` report describes one native
  measurement. Query positions and line layouts inside the callback; keep owned
  line data, not the live query, for subsequent use.
- A `RoutedEvent` can stop propagation without cancelling the default action.
  Call `prevent_default` to cancel the default behavior independently.
- Use [the operation guide](element-methods.md) for per-operation restrictions
  and [native examples](../examples/CATALOG.md#native-building-blocks) for working code.

## Keeping keyboard focus on the right record

A static button needs no ID. For a collection that can be sorted, filtered
or replaced, identify the **record**, not its position. This example keeps
focus on the same file when it moves to the top.

```ruby
require "gpui"

files = GPUI.state(%w[notes.txt report.txt todo.txt])
GPUI.run(title: "Reading order") do |ui|
  names = files.value
  ui.list(count: names.length, item_key: ->(i) { names.fetch(i) }) do |item, i|
    name = names.fetch(i)
    item.row(gap: 8) do |row|
      row.text(name)
      row.button("Move to top") { files.value = [name] + (names - [name]) }
    end
  end
end
```

- `item_key:` takes a callable on `list` or `uniform_list`. It runs only for
  requested rows, including measurement. Return a unique, stable String,
  Symbol or Integer. Duplicate keys in the same draw are rejected.
- Use `focus_key:` on `list`, `uniform_list`, or `container_query` for
  repeated viewports. On a `button`, use it for repeated controls or an
  intentionally changing label. Keep the same action at the same call site.
  Button keys are unique within a window or a single lazy row.
- Without keys the fallback uses the renderer, action site and label, and
  for lists also the index, count and text captions. A neighboring button's
  label is not a record ID. A disappearing action
  or an ambiguous group may lose focus rather than activate another item.
  The renderer cannot see hidden application IDs or distinguish arbitrary
  changes to Ruby closure data. **Always supply keys for dynamic records.**
  Keys never become callback tokens or appear in the native payload.

## Verification boundaries

The event harness compiles the bridge against GPUI's **test** platform,
not the host OS backend. It exercises window routing, resize, keyboard,
mock clipboard and dialog replies, file drop dispatch, notification actions
and image decoding. This does not certify GPU output, real system dialogs,
IME behavior, accessibility, or sustained HTS rates. Local native build
evidence is macOS arm64 only. Never run visible tests on a shared desktop
without consent.

For packaging and the limitations of opt-in restart state, see the
[CLI guide](../CLI.md). A relocatable runtime directory is not a signed
application bundle, a standalone binary, or an installer.
