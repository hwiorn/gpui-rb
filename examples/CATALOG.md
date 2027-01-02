# Runnable GPUI examples

## Start here

From a checkout, `bin/gpui examples` lists 51 ports and 13 binding demonstrations. The command `bin/gpui example --inspect hello_world` prints a JSON frame without opening a window. After building the native extension, the following commands **open windows**. With the gem installed, use `gpui` instead of `bin/gpui`; no app generation or extra gem is needed.

```sh
bin/gpui example hello_world
bin/gpui example data_table
bin/gpui example awesome_gpui/tallypad
```

Use `gpui example --path gpui/anchor` to find a source file. Copy the adjacent `media/` folder too if the example reads local images. Window programs can open multiple windows, including nine at once for `window_positioning`. Use `--inspect` before the name to avoid that. Interactive examples can ask the OS for prompts, notifications or other services; inspecting never starts the native event loop. See [the CLI](../CLI.md) for options and [element coverage](../docs/elements.md) for binding limits.

To start without a display, run `bin/gpui example toggle_headless --terminal`.
Enter `create Tea`, `ls`, `open`, `create Coffee`, `close`, `open`, then `quit`.
Only `open` launches a GUI process. Tasks stay in the terminal until exit.

## GPUI

Ruby adaptations of all **47** Rust programs in the [pinned GPUI examples](https://github.com/zed-industries/gpui/tree/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples). This counts files with a `main`, including the three nested programs, rather than auxiliary modules or only the targets enumerated in Cargo.toml. Each row links to its Ruby source and the original program. These are behavior demonstrations, not byte-for-byte ports or promises of identical platform behavior.

| Ruby example | Try this | Scope | Reference |
| --- | --- | --- | --- |
| [a11y](gpui/a11y.rb) | Change a counter and toggle a switch | Native spin and switch semantics; the task list uses plain text. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/a11y.rs) |
| [active_state_bug](gpui/active_state_bug.rb) | Press and release the same button repeatedly | Checks activation and pressed styling, not a claim to reproduce an engine bug. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/active_state_bug.rs) |
| [anchor](gpui/anchor.rb) | Hover or click eight corner and edge targets | Anchored layers use local coordinates and window snapping. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/anchor.rs) |
| [animation](gpui/animation.rb) | Retarget a spring and drag its damping control | Native position, width and color springs, eased opacity and a bouncing SVG. Release outside to finish dragging. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/animation.rs) |
| [data_table](gpui/data_table.rb) | Browse 10,000 rows of simulated quotes | 24 columns and a draggable position slider, not an overlay scrollbar. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/data_table.rs) |
| [drag_drop](gpui/drag_drop.rb) | Drag a colored item to a receiving area | Uses a typed application payload, not an OS file drag. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/drag_drop.rs) |
| [focus_visible](gpui/focus_visible.rb) | Compare pointer and keyboard focus borders | Use Tab, Shift-Tab and click to move between controls. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/focus_visible.rs) |
| [gif_viewer](gpui/gif_viewer.rb) | Switch between an animated image and a still | Local artwork; animation depends on native frame timing. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/gif_viewer.rs) |
| [gradient](gpui/gradient.rb) | Compare gradient angles, stops and interpolation | Includes sRGB, Oklab and a filled trapezoid. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/gradient.rs) |
| [grid_layout](gpui/grid_layout.rb) | Resize a responsive page across its breakpoint | Uses a 400-pixel breakpoint and proportional flex regions. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/grid_layout.rs) |
| [hello_world](gpui/hello_world.rb) | Draw a greeting and color swatches | Static, minimal first window. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/hello_world.rs) |
| [image](gpui/image.rb) | Inspect image sizes and EXIF orientation | Uses bundled files in place of HTTP sources. File → Quit closes the window. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/image/image.rs) |
| [image_gallery](gpui/image_gallery.rb) | Page through two galleries with separate caches | GPUI retains images by generation; counters describe the Ruby descriptor cache. File → Quit closes the window. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/image_gallery.rs) |
| [image_loading](gpui/image_loading.rb) | Retry a single image or reset all four | Separate timers pulse the delayed and failed slots. Finish now ends both waits. No network requests. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/image_loading.rs) |
| [input](gpui/input.rb) | Edit text, reset it and inspect key events | The key logger only listens in its focused area, not system-wide. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/input.rs) |
| [layer_shell](gpui/layer_shell.rb) | Show a clock in a Wayland layer | Requires Wayland layer-shell support; ordinary clock window elsewhere. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/layer_shell.rs) |
| [list_example](gpui/list_example.rb) | Scroll variable-height items from the bottom | Scroll position is estimated from visible rows, not measured in subpixels. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/list_example.rs) |
| [mouse_pressure](gpui/mouse_pressure.rb) | Watch trackpad pressure and stage | Force-sensitive macOS hardware or a clearly labeled manual input. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/mouse_pressure.rs) |
| [move_entity_between_windows](gpui/move_entity_between_windows.rb) | Move a shared counter between windows | Both windows are declared at launch and share state. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/move_entity_between_windows.rs) |
| [native_view](gpui/native_view.rb) | Switch, hide and split two embedded pages | Local content in WKWebView on macOS; text fallback elsewhere. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/native_view.rs) |
| [native_view_appkit_field](gpui/native_view_appkit_field.rb) | Compare native and Ruby text entry | AppKit edits stay local to the macOS view; text fallback elsewhere. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/native_view_appkit_field.rs) |
| [on_window_close_quit](gpui/on_window_close_quit.rb) | Close the windows one at a time | Two windows at startup; quitting after the last close requires a host. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/on_window_close_quit.rs) |
| [opacity](gpui/opacity.rb) | Restart a fade over nested controls | Uses original artwork instead of upstream media. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/opacity.rs) |
| [ownership_post](gpui/ownership_post.rb) | Observe a count and unsubscribe its dependent | Ruby state subscriptions replace Rust ownership primitives. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/ownership_post.rs) |
| [painting](gpui/painting.rb) | Draw freehand, constrain strokes and try stress patterns | Release outside the canvas to end a stroke. Compound contours use sampled paths. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/painting.rs) |
| [paths_bench](gpui/paths_bench.rb) | Run or pause a repeated star-path workload | A submission workload, not a GPU performance measurement. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/paths_bench.rs) |
| [pattern](gpui/pattern.rb) | Compare patterned bands and gradients | Local canvas primitives with different slash widths. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/pattern.rs) |
| [popover](gpui/popover.rb) | Open and dismiss nested popovers | Deferred layers, priority and outside-click handling. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/popover.rs) |
| [scrollable](gpui/scrollable.rb) | Explore nested perpendicular scroll regions | Includes labeled endpoints in both directions. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/scrollable.rs) |
| [set_menus](gpui/set_menus.rb) | Dispatch application menu commands | Native menu integration depends on the platform; no OS Services menu. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/set_menus.rs) |
| [shadow](gpui/shadow.rb) | Compare shadow offsets, blur and spread | Includes inset and combined shadow examples. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/shadow.rs) |
| [svg](gpui/svg.rb) | Change size and color of a local vector mark | Native tint and rotation on a constrained, original monochrome silhouette. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/svg/svg.rs) |
| [svg_animation](gpui/svg_animation.rb) | Compare retained and redrawn SVG motion | 100 spinners and 100 pulses; accepts --rerender and --max-fps N. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/svg_animation.rs) |
| [system_notifications](gpui/system_notifications.rb) | Replace, respond to and dismiss notifications | Host permissions govern delivery. Tests inspect requests and responses only. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/system_notifications.rs) |
| [tab_stop](gpui/tab_stop.rb) | Traverse custom tab order, groups and a skipped item | Uses native tab groups and keyboard focus order. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/tab_stop.rs) |
| [testing](gpui/testing.rb) | Drive a counter and reload a task | Uses deterministic Ruby interactions rather than a Rust executor. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/testing.rs) |
| [text](gpui/text.rb) | Compare sizes, fonts and inverted text | Uses available system fonts and multilingual type specimens. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/text.rs) |
| [text_layout](gpui/text_layout.rb) | Compare text alignment and decorations | Inline actions change alignment; compare underline and strikethrough. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/text_layout.rs) |
| [text_wrapper](gpui/text_wrapper.rb) | Compare clipping, wrapping and ellipses | Uses bounded paragraphs and long words with native line limits. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/text_wrapper.rs) |
| [toggle_headless](gpui/toggle_headless.rb) | Keep tasks while hiding or showing their preview | Use --terminal to open and close a separate display process. The default is an in-window console. No display server switching. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/toggle_headless.rs) |
| [tree](gpui/tree.rb) | Increase nested color-band depth | Uses canvas bands beyond 45 levels to bound serialization depth. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/tree.rs) |
| [uniform_list](gpui/uniform_list.rb) | Activate a fixed-height list item | Rows are built on demand, not all at once. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/uniform_list.rs) |
| [view_example](gpui/view_example.rb) | Edit independently owned fields and jump in documents | The cursor readout tracks explicit jumps rather than all OS caret motion. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/view_example/view_example_main.rs) |
| [window](gpui/window.rb) | Resize the window and open nested dialogs | Try popups, floating windows, titlebars and prompts. Hidden windows and apps return after three seconds on macOS only. GPUI_WINDOW_KIND sets the owner. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/window.rs) |
| [window_movable](gpui/window_movable.rb) | Compare movable and locked title bars | Compares four windows with standard and transparent title bars; host policy may override settings. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/window_movable.rs) |
| [window_positioning](gpui/window_positioning.rb) | Compare nine screen anchors | Uses the primary display rather than opening windows on every monitor. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/window_positioning.rs) |
| [window_shadow](gpui/window_shadow.rb) | Explore a client title bar and shadow settings | A client-rendered shadow preview, not a system shadow API. | [Rust](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples/window_shadow.rs) |

## Awesome GPUI

Four independent interaction studies from the [Awesome GPUI directory](https://zed-industries.github.io/awesome-gpui/) ([snapshot](https://github.com/zed-industries/awesome-gpui/tree/9795d9fcf7aca1bb4a30ee4f7e766eccbeba4491)). These are small, offline Ruby programs, not distributions of the upstream applications. Code, branding and artwork were not imported from those projects.

| Ruby example | Try this | Scope | Project |
| --- | --- | --- | --- |
| [flowlist](awesome_gpui/flowlist.rb) | Inline #tag capture, inbox, today, completion and search | Session only. No system capture panel, calendar, sync or services. | [Flowlist](https://github.com/Vulkan1125/flowlist/blob/61aa287bb7991f734acb966f9ce48c56432d715c/crates/flowlist/src/main.rs) |
| [fxcalc](awesome_gpui/fxcalc.rb) | Offline conversion, change of base, filtered currency board and mini keypad | Four invented unit rates only; not scientific mode or real exchange data. | [FXCalc](https://github.com/El3ubid/fxcalc/blob/190ee149d24a1bfa4a4a7cf67904b4910b383272/crates/app/src/main.rs) |
| [markdown_viewer](awesome_gpui/markdown_viewer.rb) | Rendered headings and lists, document switcher, split view, find and navigation | Bundled notes and a Markdown subset only; no external files, Quick Look or diagrams. | [Markdown Viewer](https://github.com/bryaneaton13/markdown-viewer/blob/91f8ddc36f89d164fc8d79a5e9d449d2968362eb/crates/app/src/main.rs) |
| [tallypad](awesome_gpui/tallypad.rb) | Line calculations, named variables and percentages | Single binary operations only; no AI, live rates or persistence. | [Tallypad](https://github.com/aimen08/tallypad/blob/570a998aab5056aba66a129daa7c8b38ad266bfa/src/main.rs) |

## Native building blocks

Use `gpui examples native` to list these demos. `gpui example --inspect native/custom`
checks the initial frame without a desktop. Omit `--inspect` to interact with it.

| ID | Ruby source and focus |
| --- | --- |
| `native/a11y` | [Disabled states, actions and nested synthetic children](native_a11y.rb) |
| `native/cache` | [Observe and evict native image entries](native_cache.rb) |
| `native/custom` | [Layout, prepaint and paint a reusable meter](native_custom.rb) |
| `native/drag` | [Filter typed payloads and draw a drag preview](native_drag.rb) |
| `native/events` | [Capture, bubbling, key bindings and cancellation](native_events.rb) |
| `native/layers` | [Measured canvas, a nested preset list, paint order and per-edge snapping](native_layers.rb) |
| `native/list` | [Measured variable-height rows and follow mode](native_list.rb) |
| `native/media` | [Image bytes, status panels, NV12 surfaces and SVG transforms](native_media.rb) |
| `native/motion` | [Render dynamic frames, easing and spring targets](native_motion.rb) |
| `native/scroll` | [Scroll handles and named anchor targets](native_scroll.rb) |
| `native/text` | [Measure styled runs, test hits and interact with links](native_text.rb) |
| `native/tips` | [Custom tooltips and group feedback](native_tips.rb) |
| `native/uniform` | [Measured uniform rows, flipped order and interactive decorations](native_uniform.rb) |

## Other binding demonstrations

[services](services.rb) has a control for every system service and shows each
result. Use it to check a real desktop by hand. Opened links reach only an
application bundle, so that part has no effect when run from a terminal.

[marks](marks.rb) shows canvas borders, SVG, underlines, decorated labels and
layers, a PNM image and oblique text, what a click reports, the window cursor
and how the window describes its frame.

[web](web.rb) is a small browser: history, an address field, the cookies of the
page and a button that clears its data. It opens a public website and needs macOS, Linux or Windows.

These are not counted as upstream programs. Run them with `gpui run examples/FILE.rb` from the checkout.

- [Container query](container_query.rb): switch layout at the width assigned to a child.
- [Image cache](image_cache.rb): keep a gallery subtree alive and change its cache generation.
- [Pixel surface](pixel_surface.rb): build NV12 color bars from separate luma and chroma planes without passing native pointers.

## Verify without a desktop

```sh
bundle exec ruby test/ports_verify.rb
bundle exec ruby test/ports_verify.rb --upstream /path/to/gpui/crates/gpui/examples
bundle exec ruby script/check.rb
```

The first command checks the catalog, hashes of the 41 original media files and the first JSON frames from an unrelated working directory. The optional upstream check compares entrypoint names and SHA-256 digests. [catalog.json](catalog.json) maps each port to a named behavior test in `test/ports_GROUP_test.rb`. The full check also exercises the native schema and draws all these programs using GPUI's in-memory platform. This does **not** validate the physical GPU, accessibility clients, actual notifications or OS-specific window effects.

See [Credits](../CREDITS.md) for source acknowledgments, adaptations and license notices.
