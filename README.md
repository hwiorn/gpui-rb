# GPUI-RB

Build desktop interfaces in Ruby with a typed builder and the GPUI 0.3
renderer. Experimental, by Tim Lee <hwiorn@gmail.com>.

```ruby
require "gpui"
GPUI.app { |ui| ui.text("Hello, Ruby!") }
```

Add state when the screen needs to change:

```ruby
require "gpui"

count = GPUI.state(0)
GPUI.run(title: "Counter") do |ui|
  ui.text("Count: #{count.value}", weight: :bold)
  ui.button("Add one") { count.value += 1 }
end
```

Keep state outside the render block. Use `GPUI.build` instead of `GPUI.run`
for a Ruby tree without opening a window. `GPUI.validate` also checks the
native schema. Neither method runs event handlers or starts timers.

## Try the GPUI examples

Explore [47 upstream examples and four community studies](examples/CATALOG.md)
without scaffolding or installing a separate app. From a source checkout:

```sh
bin/gpui examples
bin/gpui example --inspect hello_world  # JSON only, no window
bin/gpui example --path gpui/data_table
```

Once the native extension is built, `bin/gpui example hello_world` opens
a small window. Try `bin/gpui example data_table` for a virtualized quote
board or `bin/gpui example awesome_gpui/tallypad` for calculation notes.
With an installed gem use `gpui` in place of `bin/gpui`.

See [element coverage](docs/elements.md) for the upstream-to-Ruby mapping,
including platform differences and unexposed Rust APIs. The catalog links
to source and explains what changed for offline use.

## Find a native element

```sh
bin/gpui elements                                  # 14 modules, without starting GPUI
bin/gpui elements ListState::scroll_to_reveal_item # Ruby route and RBS
bin/gpui examples native                           # 13 focused binding demos
bin/gpui example --inspect native/custom           # inspect a native leaf
```

Start with `ui.text` or `ui.button`; only create a handle when a control needs
an identity that survives redraws. For example, jump to a row in a long feed:

```ruby
require "gpui"

rows = GPUI::ListState.new(count: 100_000)
GPUI.run(title: "Feed", size: [420, 360]) do |ui|
  ui.button("Jump to row 50,000") { rows.scroll_to_reveal_item(49_999) }
  ui.list(state: rows, height: 280) { |row, i| row.text("Row #{i + 1}") }
end
```

For a responsive control, [nest a list inside a measured region](examples/native_layers.rb).
For media, pass [NV12 planes](examples/pixel_surface.rb) to `ui.surface`. To reuse the
same native frame across redraws, keep the window inside `with_native`:

```ruby
require "gpui"

pixels = GPUI::PixelBuffer.from_planes(
  width: 2, height: 2,
  luma: [32, 96, 160, 224].pack("C*"), chroma: [128, 128].pack("C*")
)
pixels.with_native do |frame|
  GPUI.run(title: "Luma", size: [240, 240]) do |ui|
    ui.surface(frame, size: [200, 200])
  end
end
```

The native frame belongs to this thread and expires when the block exits.
Use the original `pixels` object to prepare a new frame later.

[Look up a native operation](docs/element-methods.md) or check
[crate-only additions](docs/element-crate.md). A matching module does not imply
unrestricted access to Rust types or every operating-system feature.

## Choose a starting point

Run `gpui templates`, then `gpui new desk --template market` (or any name below).
The project contains an editable Ruby file and a Steepfile. No template engine
or extra UI package is required.

| Templates | What to try |
| --- | --- |
| [hello](examples/hello.rb), [counter](examples/counter.rb) | A tiny window, then reactive state |
| [intake](examples/intake.rb) | Two labeled inputs, inline errors, Enter to submit, a local badge preview |
| [booking](examples/booking.rb) | Pick a date and a time, then confirm a local appointment |
| [calculator](examples/calculator.rb), [retro](examples/retro.rb) | Keyboard input, custom keys, decimal arithmetic and a recall tape |
| [planner](examples/planner.rb) | Mobile-style list and detail screens, filters, progress and task editing |
| [inventory](examples/inventory.rb) | Search and sort 100,000 records, add products, edit stock and confirm deletions |
| [market](examples/market.rb) | Zoom into candlesticks, pan through history, follow live ticks and simulate orders |
| [studio](examples/studio.rb) | Edit multiple documents, jump to a line, search both ways, replace, undo and import/export UTF-8 |
| [board](examples/board.rb) | Drag cards between lanes, filter, edit, undo and reopen a saved JSON project |

See [From a utility to a workspace](docs/studio.md) for reusable components,
resizable layouts, persistence limits and window-free interaction tests using
`GPUI::Testing::Driver`. The examples do not connect to live services.

## Run from a source checkout

The app itself needs no installation. From the repository root:

```sh
bin/gpui new badge --template intake
bin/gpui run badge/app.rb
```

If you already have the app, just run the second command. On a fresh
checkout, [build the native library](docs/release.md) once per Ruby ABI
with `ruby script/native.rb compile` before opening a window. The command
`bin/gpui inspect badge/app.rb` prints the first frame without a native build
or a window. See the [CLI guide](CLI.md) for Ruby dependencies and optional
type checking with Steep.

## Use an installed gem

Use a maintained CRuby such as 3.4 or 4.0. With a matching precompiled gem,
no local Rust compiler is required. For example, on Apple Silicon:

```sh
gem install ./pkg/gpui-0.0.1.pre.1-arm64-darwin.gem
gpui new my_app
gpui run my_app/app.rb
```

For a source install, see [building and verifying gems](docs/release.md). The
[CLI](CLI.md) can package an app with an explicit asset list. For a
standalone directory on POSIX, supply a trusted, relocatable Ruby runtime
with `--runtime`; the CLI does not fetch a runtime or create an OS installer.

## Native demo (macOS, Rust stable, Ruby 4)

```sh
cargo rustc --manifest-path ext/gpui/Cargo.toml --lib -- -C link-arg=-Wl,-undefined,dynamic_lookup
mkdir -p .omnia/build/gpui
cp ext/gpui/target/debug/libgpui_native.dylib .omnia/build/gpui/gpui_native.bundle
ruby -Ilib -r./.omnia/build/gpui/gpui_native examples/counter.rb
```

Run on the main thread in a standalone process. The event loop holds the Ruby GVL;
the macOS bridge is designed to stop the loop on last-window close and return
to Ruby. This physical desktop behavior still needs separate verification.
Click and input errors propagate back to the caller. Do not block in handlers.

Build a local source gem with `gem build gpui.gemspec` and install with
`gem install ./gpui-0.0.1.pre.1.gem`. Rust and platform build tools are required.
See [CLI usage](CLI.md) for scaffolding, inspection, and process restart.

## API map

- `GPUI.app` and `GPUI.run` open a window. The block receives an explicit typed builder.
- `GPUI.state`, `GPUI.computed`, `GPUI.batch`: replace values with `value=`.
  Strings, arrays and hashes are copied and frozen. Use replacement rather
  than in-place mutation for custom objects too.
- `GPUI::Form` binds named string fields to `ui.field`. Validators return nil
  or a message. `submit` only yields valid values.
- `GPUI::History` keeps bounded undo/redo snapshots. Its `save` marks a clean
  revision in memory. [Write a local project](docs/studio.md#save-a-board)
  explicitly with `GPUI::JsonStore`.
- `ui.component(instance)` renders a reusable GPUI::Component.
  `ui.memoized(instance)` caches pure output by tracked state reads and button style.
  Click updates send changed top-level nodes; structural changes use full replacement.
- `theme:` accepts :plain, :dark, :retro or GPUI::Theme; `density:` accepts
  :compact, :normal or :comfortable. Use `GPUI.style` with `#RRGGBB` or
  `#RRGGBBAA` colors. Set a [gradient](examples/gpui/gradient.rb),
  `GPUI.pattern`, `GPUI.checkerboard` or [shadows](examples/gpui/shadow.rb)
  directly on the element without painting a separate canvas.
- [Grid layout](examples/gpui/grid_layout.rb) uses native row/column lines
  and spans. Sizes and `flex_basis:` accept pixels, `"0%"` through `"100%"`
  or `:auto`. Use `right:` and `bottom:` for anchored edges, `margin_x:` and
  `margin_y:` for outer spacing, and `flex_shrink: 0` for fixed controls.
  Text inherits `font_size:`, `line_height:` and `white_space:` from the
  container unless explicitly overridden.
- [Custom button](examples/power.rb): label and interaction remain on the button.
  The appearance proc builds a noninteractive face using layouts, text or canvas.
  [Keyboard controls](examples/keyboard.rb) support Tab, Shift+Tab,
  Enter, Space, `disabled:` and `tooltip:`.
- [Controls](examples/controls.rb): tabs, checkbox, paged table and selection.
  [Virtual table](examples/virtual.rb): rows fetched by range. Add
  `selected:` and a block for row activation. [Explorer](examples/explorer.rb)
  combines a virtual tree with a 100,000-record table.
- [Simulated quotes](examples/quotes.rb): set `widths: [nil, 96]` and
  `alignments: [:left, :right]` on a two-column virtual table. A `nil` width
  shares remaining space. With a bound selection, Tab focuses the list,
  arrows, Page Up/Down and Home/End move the highlight, and Enter, Space
  or a click activates a row. Moving the highlight never calls the block.
- [Input](examples/input.rb) binds one editor to each string state.
  The default field pairs dark ink with white paper independently of its
  parent. Pass `style: GPUI.style(color: "#eeeeee", background: "#17191c")`
  to customize both together.
  [Multiline](examples/multiline.rb) supports grapheme-aware navigation,
  Home/End and Shift selection. The [editor](examples/editor.rb) adds
  `wrap: true`, read-only fields, change/submit callbacks and bounded
  undo/redo. [Highlights](examples/highlights.rb) style the editable source;
  [rich text](examples/rich_text.rb) displays inline spans without an editor.
- [Calculator](examples/calculator.rb) uses a grid of ordinary buttons.
  [Forms](examples/forms.rb) adds single choice, integer stepper and progress.
  [Slider](examples/slider.rb) adjusts a bounded number, in whole or decimal steps, with the mouse,
  arrows, Home or End. [Search](examples/search.rb) combines a text filter
  with virtual results; create the picker once outside the render block.
- [Adaptive layout](examples/adaptive.rb) shows `align:`, `justify:`, `wrap:`,
  `grow:`, size constraints and fonts. Layout alignment is for rows and columns.
  [Charts](examples/chart.rb) draw immutable polylines and filled polygons.
  [Project hours](examples/labels.rb) draws text and bars in one canvas
  and responds to the pointer and keyboard.
  [Layers](examples/layers.rb) position content with `left:` and `top:`;
  [panes](examples/panes.rb) combine a draggable split and horizontal scrolling.
  [Responsive](examples/responsive.rb) receives the actual viewport on open
  and subsequent size changes through `on_resize:`.
- `GPUI.desktop.copy_image` and `paste_image` exchange encoded images with other
  programs; show the result with `ui.image_bytes(image.bytes)`. `paste_paths`
  reports copied files. On Linux, other programs cannot paste these images and
  copied files are not reported.
- During a long export call `GPUI.desktop.prevent_sleep("Exporting")`, then
  `allow_sleep`. `on_system_event:` receives `:sleep`, `:wake` or `:thermal`; keep it short.
- An installed macOS application receives its links through `on_open_urls:`.
  Treat them as untrusted input. `GPUI.desktop.register_url_scheme` asks macOS
  to use the application for a scheme.
- `commands.dock_menu { |menu| menu.item("New", :create) }` adds registered
  commands to the macOS dock icon.
- Keep passwords and tokens in the system keychain with
  `GPUI.desktop.store_credential`, `read_credential` and `delete_credential`,
  not in a file. Check the error passed to the block.
- On macOS, Linux and Windows, `web = GPUI::WebView.new("https://example.com/", profile: "com.example.app")`
  and `ui.web_view(web)` show a website. `web.cookies`, `set_cookie`,
  `delete_cookie` and `clear_data` manage its cookies, `web.evaluate` runs a
  script, and `on_navigate:`, `on_load:` and `on_message:` report back. A
  profile keeps logins between runs; without one they stay in memory. Websites
  can send messages and links, so check both. Linux needs WebKitGTK, for example
  the package `libwebkit2gtk-4.1-0`; without it the page says so. Windows uses WebView2, where
  a page covers menus and notices that GPUI draws over it. Downloads, `prompt()`, the camera
  and the microphone are not supported.
- `on_appearance:` receives `:light` or `:dark`. `GPUI.desktop.window_info` and
  `displays` report placement. On macOS, `preview_file` opens Quick Look and
  `GPUI::WindowFeatures.new(tab_group: "notes")` lets windows share tabs.
- `on_keystroke:` observes the keys of a window, including text typed into its
  fields, so do not log them. `on_system_event:` also reports `:quit`, when an
  application should save with ordinary Ruby file calls. Closing the last window
  is not a quit; handle that in `on_close_request:`.
- `GPUI.style` also takes `cursor:`, single sides and corners such as
  `padding_left:` or `radius_top_left:`, `align_self:`, `aspect_ratio:`,
  `visible:`, font `weight:`, `italic:` and OpenType `font_features:`.
- `GPUI.desktop.load_font(*paths)` makes font files available to `font:` styles
  for this run, once its block has run. `font_names`, `font_metrics` and `measure_text` describe fonts
  without drawing.
- `GPUI.desktop.focus(:search)` focuses the control with that `focus_key:`,
  and `GPUI.desktop.quit` closes every window and returns from `GPUI.run`.
  Pass `on_reopen:` to `GPUI.windows` to stay alive without windows on macOS.
  Use `interactive(capture: true)` for sliders and splitters.
- A command needs no `shortcut:`. Menu items take `checked:`, change it with
  `GPUI.desktop.check_command`, and `menu.edit(:copy)` adds a standard edit item.
- `event_scope` bindings accept modifiers and chords, such as
  `"ctrl-k ctrl-s"`. `Commands#shortcuts` lists every command for a palette.
- `WindowFeatures` can open a window `maximized:` or limit its `frame_rates:`,
  and `GPUI.desktop.prompt` takes `default:` and `cancel:` button indexes for
  Return and Escape on macOS.
- A button block that requires an argument receives a `ClickEvent` with modifiers,
  the click count and `keyboard`. Canvas blocks can also draw `image` bytes and
  `clip` other shapes to a box.
- Press events carry `click_count` and `first_mouse` (reliable on macOS only),
  wheel events a `stage`.
  A focusable `event_scope` can listen for `:focus_in` and `:focus_out`.
  Canvas strokes take `cap:` and `join:`, and fills take `fill_rule:`.
- `on_key_intercept:` sees a key before fields and shortcuts; return `true` to
  consume it. A macOS input method, such as Korean, takes the keys it composes
  first, so do not rely on it to block typing. `on_visibility:` receives `false` while a window is fully covered
  or minimized, a good time to pause animation or polling.
- `GPUI.desktop.input_state` reports the pointer and held modifiers, and
  `GPUI.desktop.platform` the compositor, window buttons and text rendering.
  Call `start_move` from a press handler to drag a window by your own titlebar.
- `on_missing_text:` receives characters no installed font can draw. GPUI 0.3.0
  reports them on Linux only. Pass
  `replace: false` to `store_credential` to keep an existing item (macOS only).
- For unsaved work, return `false` from `on_close_request:` to keep the window
  open, ask with `GPUI.desktop.prompt`, then call `GPUI.desktop.close`.
  Cmd-Q, the Dock and logging out ask every window the same question on macOS, and one
  `false` keeps the application open. After `true` the process can end before queued
  commands run, so save with ordinary Ruby calls.
  `on_activate:` receives `true` or `false` when the window gains or loses focus.
- [Workspace](examples/workspace.rb) combines movable dock tabs, a multiline
  note and a 100,000-row simulated feed. [Drag and drop](examples/drag.rb)
  transfers strings within one window. [Desktop](examples/desktop.rb)
  accepts OS file drops as paths without reading the files.
- [Crosshair](examples/crosshair.rb) uses `ui.interactive` with a canvas.
  [Keypad](examples/keypad.rb) adds `on_key_down:` and `on_key_up:` to a
  focusable surface. Tab stays available for navigation. Keys are observed,
  not consumed, so registered application shortcuts can also run.
  A clickable `ui.div` can contain buttons and inputs that keep their own
  actions. Use `active:` for a pressed color and `tooltip: GPUI.tooltip(...)`
  for a rich hint.
  [Painting](examples/gpui/painting.rb) uses quadratic curves, arcs and
  continuous dashes. [Reusable paths](examples/gpui/paths_bench.rb) can
  be filled and stroked separately. For narrow chart cells, use
  `pen.text(8, 6, "123.45", color: "#242424", width: 68, align: :right,
  overflow: :ellipsis)`; `:clip` is the default with a width.
  [Motion](examples/motion.rb) animates a numeric state with a cancellable task.
  [Animation](examples/gpui/animation.rb) uses a native `spring_phase` for
  width and color and an SVG with `easing: :bounce`.
  [Image loading](examples/gpui/image_loading.rb) retries each local image
  separately and loops a native opacity sequence while waiting.
  `ui.vector_image` handles a restricted SVG subset including paths and transforms.
  [Video](examples/video.rb) plays a silent local MP4/MOV preview with
  optional FFmpeg; see [limits](docs/coverage.md).
- [Windows](examples/windows.rb) registers multiple independently routed windows.
  [Window controls](examples/gpui/window.rb) opens popups, nested dialogs and
  floating windows using the same `app.window` call as at startup. Use
  `GPUI.desktop.resize(width, height)` to request a new content size.
  The temporary hide controls are macOS-only and restore after three seconds.
  [Menus](examples/menu.rb) share layout across windows but resolve commands
  in the active window. A command with only disabled menu entries has no
  keyboard shortcut. Direct programmatic dispatch remains available.

## Form controls

```ruby
require "gpui"

zoom = GPUI.state(100)
city = GPUI::Picker.new(["Berlin", "Boston", "Seoul"], selected: GPUI.state("Seoul"))
GPUI.run(title: "Settings") do |ui|
  ui.slider("Zoom (%)", zoom, min: 50, max: 200, step: 10)
  ui.picker("City", city) { |name| GPUI.desktop.notify("Selected #{name}") }
end
```

For an inline date picker, keep the calendar outside the render block:

```ruby
require "gpui"

date = GPUI::Calendar.new("2028-02-28", max: "2028-04-30")
GPUI.app do |ui|
  ui.date_picker(date)
  ui.text("Selected: #{date.value}")
end
```

A slider calls its optional block only after the value changes. The bounds
are inclusive, even when the final interval is shorter than `step:`.
Set `disabled: true` to remove it from interaction and keyboard navigation.
Picker choices are unique, nonblank strings. Editing `city.query.value`
filters them without changing `city.selected.value`. Tab into the results
and press Enter or Space to commit, or click a result. Clearing the query
restores the full list.

Keyboard focus follows a slider's value state or a virtual table's selection
state, not its position among enabled controls. When reordering custom
`interactive` surfaces or showing multiple controls bound to the same state,
give each a stable, distinct `focus_key:` (a nonblank string, symbol or
integer), for example `ui.slider("Zoom", zoom, min: 50, max: 200, focus_key: :toolbar)`.
Without explicit keys, repeated bindings and anonymous surfaces are matched
in render order. Removing a focused control does not focus its replacement.

## Work outside render blocks

```ruby
status = GPUI.state("Ready")
GPUI.run(on_open: -> { GPUI.tasks.after(1) { status.value = "Started" } }) do |ui|
  ui.text(status.value)
  ui.button("Read") do
    GPUI.tasks.async { File.read("README.md") }
        .on_success { |text| status.value = text.lines.first.to_s }
        .on_error { |error| status.value = error.message }
  end
end
```

Use `GPUI.tasks` in `on_open` or an event callback. Timers use seconds;
`every` coalesces missed intervals. The active loop polls for work at
roughly 16 ms intervals, not a real-time guarantee. Up to four Ruby workers
per window can perform blocking work. Write state in the completion callback
on the UI thread, not in a worker. Cancellation and window closure suppress
future callbacks but do not kill an in-flight thread. See [tasks](examples/tasks.rb).

## Desktop services

Use `GPUI.desktop` only inside a window callback (including `on_open`).
It queues work for that window, not a global active window:

```ruby
ui.button("Choose files") do
  GPUI.desktop.choose_paths(multiple: true) do |paths|
    GPUI.desktop.notify("Selected #{paths.size}") if paths
  end
end
```

`choose_paths`, `save_path` and `prompt` return their results through
blocks; cancellation is `nil`. `paste` also passes `nil` for non-text
clipboard contents. Use `notify` for transient in-app notices. Only
`system_notification` requests platform delivery; it requires a shared
reverse-domain `app_id:` and is subject to OS settings. Reusing a tag
replaces its pending action in that window. Use `dismiss_notification` to
withdraw it. A closed window ignores outstanding replies.

## Scope

Experimental macOS arm64 build. Other platforms, IME composition and sustained
high-frequency workloads are not certified. See [packaging](docs/release.md) for source and native gems.

[MIT](LICENSE) for original work. See [Credits](CREDITS.md) for the GPUI
adaptations, example sources and third-party notices.

```ruby
require "gpui"

count = GPUI.state(0)
tree = GPUI.build do |ui|
  ui.column(gap: 8) do |col|
    col.text("Count: #{count.value}", weight: :bold)
    col.button("+") { count.value += 1 }
  end
end
```

## Editor setup

Run `bundle install`. Configure an LSP client to launch
`bundle exec steep langserver` at the repository root for Ruby files.
Open `examples/counter.rb` and type `col.` inside the column block.
Try `GPUI.style(column_` for grid placement or `GPUI.style(flex_` for
sizing. Inside `GPUI::Path.new { |path| ... }`, type `path.` for the curve
and arc methods. Use `GPUI.desktop.` for window services. Start typing a keyword prefix in Steep 1.10: a blank
argument list may not offer keyword completions.
The Steepfile checks examples; add your application's source directory
with another `check` entry. In a separate project using the gem, add
`library "gpui"` to your Steep target to load the packaged signatures.

Use nonnegative integer gaps, positive integer sizes and weights
from :thin to :black. State checks the initial class at runtime (booleans can toggle);
generic collection contents are not checked at runtime.

## Checks

```sh
bundle exec ruby script/check.rb
ruby script/bench_table.rb
```

The first command checks Ruby tests, Steep diagnostics and actual LSP
responses, Rust formatting, native schema validation, editor/navigation
tests, the example catalog and in-memory GPUI platform events. The second measures Ruby snapshots, patch
sizes and range reads; it is not a GPU or end-to-end latency benchmark.

Visible macOS tests are excluded by default. Only with explicit permission
on a dedicated desktop, set GPUI_GUI_TESTS=1 and run test/lifecycle.rb
with lib and .omnia/build on RUBYLIB. This opens and activates windows.
Run test/web_view_gui.rb the same way on macOS, Linux or Windows, with GPUI_NATIVE set to the
built extension. test/web_view_input.rb sends real input on Windows, or
on an X11 display of its own with xdotool.

## Headless validation

With the native extension installed, use `GPUI.validate(size: [480, 320]) { |ui| ui.text("Hello") }`
to check the Ruby tree against the native frame schema without starting an
event loop. It evaluates the UI block but does not activate buttons.
See [coverage](docs/coverage.md), [layouts](examples/layout.rb), and
[command registration](examples/commands.rb). Use `ruby test/installed.rb DIR`
from the checkout to check an isolated gem installation.
