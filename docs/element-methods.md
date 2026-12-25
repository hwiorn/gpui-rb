# From a GPUI element operation to Ruby

Search the installed guide with `gpui elements`, `gpui elements on_hover` or `gpui elements ListState::splice`. To try a case without opening a window, use `gpui example --inspect native/list`.

These are **280 unique declarations**, not 280 widgets or 280 identical bindings. The [14 modules and 56 public types](elements.md) come from [upstream 3a887c8](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/mod.rs). The extension builds against [gpui 0.3.0](https://docs.rs/crate/gpui/0.3.0/source/src/elements/). Its element files contain 312 declarations; [34 additional names](element-crate.md) have separate entries. Moved methods are matched by owner and name. Upstream `Img::extensions_for` and `StatefulInteractiveElement::aria_disabled` have no same-named declaration in those crate files. See the version-specific equivalents below.

- **Ruby (272)**: a public builder, keyword or reader provides the operation, sometimes under another name.
- **Scoped (0)**: reserved for operations with only a partial Ruby counterpart.
- **Managed (7)**: use a Ruby definition or stable key. The engine owns scheduling, identity or storage.
- **Hidden (1)**: no public binding. The sole entry is an unstable Rust macro implementation detail.

Use the labels to choose a Ruby entry point, not as an API compatibility percentage. A Ruby route can return an owned value instead of a borrowed Rust object. The last column identifies callback lifetimes, input formats and platform requirements. The runtime test matrix in `test/native_scope_test.rb` exercises the previously scoped routes alongside the in-memory native suites.

## Reproduce the comparison

From a checkout, run `bundle exec ruby script/audit_elements.rb` to check the module, builder, RBS, Rust and test references. Pass `--upstream PATH --crate PATH` to verify both trees. The same options on `ruby script/element_inventory.rb` rebuild these inventories using a locked, offline Rust parser (requires its crates in the Cargo cache). A name match does not test behavior. Run `bundle exec ruby script/check.rb` for Ruby, type and in-memory native checks.

For this deeper comparison, Rust syntax trees were parsed with `syn 2.0.119`. Inspect top-level declarations in each exported element file. Keep public free functions, public functions in inherent impls on public structs or enums from that file, and all method declarations on public traits. Exclude test-only items, nested helper modules, non-public types, implementations of traits, macro expansion, fields, constants, inherited methods and operations defined outside these files. Do not filter by target OS. Include syntactically public, doc-hidden functions. Sort unique `module::Type::method` or `module::function` names bytewise, one per line with trailing LF.

- Upstream SHA-256: `9dd66601bd7f6835a8d67265145b82b1c860cef63a8aa9a84759698aff77da9e`. The earlier [6aa42c9 example baseline](https://github.com/zed-industries/gpui/blob/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/src/elements/mod.rs) yields the same list.
- gpui 0.3.0 SHA-256: `0da7b6b4bac8ca97e285039cba7f96569612cff6176ef1bd332d6b349373855f`.

| Module | Ruby | Scoped | Managed | Hidden | Total |
| --- | ---: | ---: | ---: | ---: | ---: |
| [`anchored`](#anchored) | 8 | 0 | 0 | 0 | 8 |
| [`animation`](#animation) | 11 | 0 | 0 | 0 | 11 |
| [`canvas`](#canvas) | 1 | 0 | 0 | 0 | 1 |
| [`container_query`](#container_query) | 1 | 0 | 0 | 0 | 1 |
| [`deferred`](#deferred) | 3 | 0 | 0 | 0 | 3 |
| [`div`](#div) | 4 | 0 | 0 | 0 | 4 |
| [`image_cache`](#image_cache) | 1 | 0 | 0 | 0 | 1 |
| [`img`](#img) | 9 | 0 | 0 | 0 | 9 |
| [`interactivity`](#interactivity) | 149 | 0 | 7 | 0 | 156 |
| [`list`](#list) | 33 | 0 | 0 | 0 | 33 |
| [`surface`](#surface) | 2 | 0 | 0 | 0 | 2 |
| [`svg`](#svg) | 6 | 0 | 0 | 0 | 6 |
| [`text`](#text) | 26 | 0 | 0 | 1 | 27 |
| [`uniform_list`](#uniform_list) | 18 | 0 | 0 | 0 | 18 |
| **Total** | 272 | 0 | 7 | 1 | 280 |

## [`anchored`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/anchored.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `anchored` | `ui.anchored` wraps a child in a positioned layer. [RBS](../sig/layers.rbs) |
| `Anchored` | Ruby | `anchor`, `offset`, `position`, `position_mode`, `snap_to_window` | Choose `anchor:`, `offset:`, `x:` / `y:`, `position_mode:` and `fit:`. [RBS](../sig/layers.rbs) |
| `Anchored` | Ruby | `attach` | Supply `attach:` and the rectangle `corner:`. [RBS](../sig/layers.rbs) |
| `Anchored` | Ruby | `snap_to_window_with_margin` | Pass a single inset or independent edge insets via `margin:`. [RBS](../sig/layers.rbs) |

## [`animation`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/animation.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| `Animation` | Ruby | `new`, `repeat`, `repeat_synced`, `with_steps`, `with_max_fps` | Use `GPUI::Animation.new(duration_ms:)`. Its immutable modifiers return a new timing, including a shared clock for `repeat_synced`. [RBS](../sig/motion.rbs) |
| `Animation` | Ruby | `with_easing` | Use `timing.with_easing { |t| t * t }` for live normalized progress or `GPUI::Animation.sample` to bake a curve once. A live callback must return a finite number. [RBS](../sig/motion.rbs) |
| `AnimationExt` | Ruby | `with_animation`, `with_animations`, `with_spring` | `ui.with_animation`, `ui.with_animations` and `ui.with_spring` take style tracks and/or a live `render_frame:`. Use `frame.content { |body| ... }` for measured drawing, images and controls, or `frame.button` directly. Keep the live subtree small; place recursive animation outside it. [RBS](../sig/motion.rbs) |
| `AnimationElement` | Ruby | `map_element` | Pass `map_element: GPUI.map_element { |child, body| child.mount(body) }` to transform the real subtree once at construction. Wrap `child.mount` in a layout or omit it to replace the child. A plain callable instead returns a `GPUI.style` per sample. [RBS](../sig/motion.rbs) |
| `SpringAnimationElement` | Ruby | `map_element` | Pass `map_element: GPUI.map_element { |child, body| child.mount(body) }` to transform the real subtree once at construction. Wrap `child.mount` in a layout or omit it to replace the child. A plain callable instead returns a `GPUI.style` per sample. [RBS](../sig/motion.rbs) |

## [`canvas`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/canvas.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `canvas` | `ui.measured_canvas(prepaint:)` gives both phases the native bounds and passes the prepaint result to the drawing block. `ui.canvas` records a fixed scene. Use `ui.interactive` for input. Drawing commands are exposed, not a borrowed GPU context. [RBS](../sig/drawing_hooks.rbs) [RBS](../sig/drawing.rbs) |

## [`container_query`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/container_query.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `container_query` | `ui.container_query(fractional: true)` receives logical pixel width and height. Compose siblings, inputs, measured canvases and buttons. Nest `ui.scroll`, `ui.list`, `ui.uniform_list` or another query. Children belong to the current measurement. [RBS](../sig/container_query.rbs) [RBS](../sig/lists.rbs) [RBS](../sig/scroll_handle.rbs) |

## [`deferred`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/deferred.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `deferred` | `ui.deferred` postpones painting a child. [RBS](../sig/layers.rbs) |
| `Deferred` | Ruby | `priority`, `with_priority` | Set `priority:` or read the resulting `Deferred#priority`. [RBS](../sig/layers.rbs) |

## [`div`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/div.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `div` | `ui.div` groups children in a block, row or column. [RBS](../sig/div.rbs) |
| `Div` | Ruby | `image_cache` | Pass `image_cache: provider` to `ui.div`. A shared `GPUI::ImageProvider` accepts paths or owned image assets. A string or symbol keeps the short keyed form. [RBS](../sig/div.rbs) [RBS](../sig/image_provider.rbs) |
| `Div` | Ruby | `on_children_prepainted`, `with_dynamic_prepaint_order` | Use `on_children_prepainted:` to receive child rectangles and `prepaint_order:` to return a permutation. Paint order is unchanged. [RBS](../sig/div.rbs) [RBS](../sig/drawing_hooks.rbs) |

## [`image_cache`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/image_cache.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `image_cache` | Use `ui.image_cache(provider)` to share a `GPUI::ImageProvider` across descendants, or `ui.image_cache(:photos, capacity: 32, store: store)` for a bounded tree. Increment the generation or call `provider.invalidate` to replace the cache. [RBS](../sig/image_cache.rbs) [RBS](../sig/image_provider.rbs) [RBS](../sig/image_store.rbs) |

## [`img`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/img.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `img` | `ui.img` and `ui.image` accept local paths, a `registry:` loader, or a named asset with `cache: provider`. `ui.image_bytes` accepts owned encoded data; `ui.cached_image` displays decoded pixels. Load remote data explicitly in application code. [RBS](../sig/image.rbs) [RBS](../sig/image_provider.rbs) |
| `Img` | Ruby | `image_cache` | Pass `cache: provider` to `ui.image`, `ui.img` or `ui.image_bytes` to share a `GPUI::ImageProvider` even without a parent cache. Use `provider.store` to inspect each entry. [RBS](../sig/image.rbs) [RBS](../sig/image_provider.rbs) [RBS](../sig/image_store.rbs) |
| `Img` | Ruby | `extensions` | `GPUI::Image.extensions` lists the pinned decoders. Decoder capability does not bypass local file validation. [RBS](../sig/image.rbs) |
| `Img` | Ruby | `extensions_for` | `GPUI::Image.extensions_for(registry)` lists extensions for a `GPUI::ImageRegistry`. Register a local loader with `registry.register("pic") { |path| ... }` or use `:default` for the built-in list. The registry is explicit rather than process-global. [RBS](../sig/image.rbs) |
| `StyledImage` | Ruby | `grayscale`, `object_fit` | The `grayscale:` and `fit:` keywords set native image rendering. [RBS](../sig/image.rbs) |
| `StyledImage` | Ruby | `image_style` | Pass a `GPUI::ImageStyle` with `image_style:` to a file or memory image. Read `image.image_style` to reuse its fit, grayscale and status choices. Explicit per-image keywords take precedence. [RBS](../sig/image.rbs) |
| `StyledImage` | Ruby | `with_fallback`, `with_loading` | Supply text, `ui.image_status`, or a component built with `ui.image_content { |body| ... }` to `loading:` or `fallback:`. A missing file or rejected registry value can show a retry button. Only the displayed branch receives native input. [RBS](../sig/image.rbs) |

## [`interactivity`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/interactivity.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| `DragMoveEvent` | Ruby | `drag`, `dragged_item` | Read `event.drag` or `event.dragged_item`. Matching `GPUI::DragChannel` endpoints share the original Ruby object by identity; only a session token travels through the bridge. [RBS](../sig/drag.rbs) |
| `ScrollHandle` | Ruby | `new`, `offset`, `max_offset`, `bounds`, `top_item`, `bottom_item`, `children_count`, `bounds_for_item`, `logical_scroll_top`, `logical_scroll_bottom` | Pass `GPUI::ScrollHandle.new` as `handle:`. Query the latest real viewport and child measurements; before native prepaint readers can be `nil`. [RBS](../sig/scroll_handle.rbs) |
| `ScrollHandle` | Ruby | `scroll_to_bottom`, `scroll_to_item`, `scroll_to_top_of_item`, `set_offset` | Move a mounted scroll viewport by child index or pixel offset. Commands are consumed on the owning window. [RBS](../sig/scroll_handle.rbs) |
| `ScrollAnchor` | Ruby | `for_handle`, `scroll_to` | Build `GPUI::ScrollAnchor.for_handle(handle)` or call `handle.anchor`. Place `ui.scroll_anchor(anchor)` and call `anchor.scroll_to`. [RBS](../sig/scroll_handle.rbs) |
| `InteractiveElement` | Ruby | `capture_action`, `on_action`, `on_boxed_action` | Route `:action` through `capture:` and `bubble:` on `ui.event_scope`. Bind a `GPUI::ScopeAction` or call `GPUI.desktop.dispatch_action`. Use `actions:` to match names or exact immutable payloads, then inspect `event.action` and `event.payload`. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `capture_any_mouse_down`, `capture_any_mouse_up` | Use `capture: [:press, :release]` on `ui.event_scope`. No button filter is required. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `capture_key_down`, `capture_key_up`, `on_key_down`, `on_key_up` | Subscribe to `:key_down` and `:key_up` in `capture:` or `bubble:` and read a `RoutedEvent`. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `capture_mouse_pressure`, `capture_pinch`, `on_mouse_pressure`, `on_pinch` | Subscribe to `:pressure` and `:pinch` in `capture:` or `bubble:`. Requires events from the host device. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `on_any_mouse_down`, `on_mouse_down`, `on_mouse_up`, `on_mouse_move` | Use `bubble: [:press, :release, :move]` and optional `button:` on `ui.event_scope`. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `on_mouse_down_out`, `on_mouse_up_out` | Subscribe to `:press_out` and `:release_out` in `capture:`. For pointer ownership beyond the pressed element use `ui.interactive`. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `on_mouse_exit`, `on_modifiers_changed`, `on_back_gesture` | Use `:exit` (the native window exit), `:modifiers` and `:back` in `bubble:`. GPUI claims the back gesture. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `on_scroll`, `on_scroll_wheel` | `bubble: [:wheel]` carries the normalized delta. The legacy wheel spelling is an alias, not a second callback. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `block_mouse_except_scroll`, `window_control_area` | Set `hit_test: :except_scroll` or `window_control_area:` for drag and window buttons. Host support varies. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `can_drop`, `on_drag_move`, `on_drop` | `ui.drop_target` accepts `can_drop:`, `on_drag_move:` and `on_drop:`. Match a `GPUI::DragChannel` by identity in any window of the application, a `payload_kind:` by name, or a string by default. [RBS](../sig/drag.rbs) |
| `InteractiveElement` | Ruby | `on_file_drop_exit` | Use `ui.file_drop` to observe an external file drag leaving its target. [RBS](../sig/desktop.rbs) |
| `InteractiveElement` | Ruby | `focus`, `focus_visible`, `tab_index`, `tab_stop`, `in_focus` | Set `focus:`, `focus_visible:`, `tab_index:`, `tab_stop:` and `in_focus:` on a button. [RBS](../sig/gpui.rbs) |
| `InteractiveElement` | Ruby | `group`, `group_hover`, `hover` | Name a `group:` on a div and use `group_hover:` on a descendant with `GPUI.style(hover:)`. Ordinary hover needs no group. [RBS](../sig/div.rbs) [RBS](../sig/gpui.rbs) |
| `InteractiveElement` | Managed | `id`, `track_focus` | `focus_key:` or `event_scope(key:, focusable:)` associates a stable owner with a GPUI ID and focus handle. Ruby cannot alias a native pointer. [RBS](../sig/gpui.rbs) [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Managed | `interactivity` | `GPUI::Interactivity` defines native custom leaf callbacks. `ui.event_scope` composes behavior around children. Neither exposes a mutable Rust reference. [RBS](../sig/custom_element.rbs) [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `tab_group` | Wrap a focus group in `ui.tab_group` with its tab index. [RBS](../sig/accessibility.rbs) |
| `InteractiveElement` | Ruby | `debug_selector` | Set `ui.event_scope(debug_selector:)` for builds that record selectors. `GPUI::EventScope.debug_selectors?` reports the loaded extension’s capability. As in GPUI, a release build need not retain diagnostic selectors. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `key_context`, `occlude` | `ui.event_scope(key_context:)` supplies a simple context identifier. Set `hit_test: :occlude` to stop hit testing behind the scope. [RBS](../sig/event_scope.rbs) |
| `InteractiveElement` | Ruby | `drag_over`, `group_drag_over` | Use `drag_over:` for a `GPUI.style` or a callable receiving the accepted payload. Combine `group:` and `group_drag_over:` for the enclosing group. A highlight may not contain another hover layer. [RBS](../sig/drag.rbs) |
| `Interactivity` | Ruby | `capture_action`, `on_action`, `on_boxed_action` | Route `:action` through `capture:` and `bubble:` on `ui.event_scope`. Bind a `GPUI::ScopeAction` or call `GPUI.desktop.dispatch_action`. Use `actions:` to match names or exact immutable payloads, then inspect `event.action` and `event.payload`. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `capture_any_mouse_down`, `capture_any_mouse_up` | Use `capture: [:press, :release]` on `ui.event_scope`. No button filter is required. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `capture_key_down`, `capture_key_up`, `on_key_down`, `on_key_up` | Subscribe to `:key_down` and `:key_up` in `capture:` or `bubble:` and read a `RoutedEvent`. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `capture_mouse_pressure`, `capture_pinch`, `on_mouse_pressure`, `on_pinch` | Subscribe to `:pressure` and `:pinch` in `capture:` or `bubble:`. Requires events from the host device. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `on_any_mouse_down`, `on_mouse_down`, `on_mouse_up`, `on_mouse_move` | Use `bubble: [:press, :release, :move]` and optional `button:` on `ui.event_scope`. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `on_mouse_down_out`, `on_mouse_up_out` | Subscribe to `:press_out` and `:release_out` in `capture:`. For pointer ownership beyond the pressed element use `ui.interactive`. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `on_mouse_exit`, `on_modifiers_changed`, `on_back_gesture` | Use `:exit` (the native window exit), `:modifiers` and `:back` in `bubble:`. GPUI claims the back gesture. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `on_scroll`, `on_scroll_wheel` | `bubble: [:wheel]` carries the normalized delta. The legacy wheel spelling is an alias, not a second callback. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `block_mouse_except_scroll`, `window_control_area` | Set `hit_test: :except_scroll` or `window_control_area:` for drag and window buttons. Host support varies. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `can_drop`, `on_drag_move`, `on_drop` | `ui.drop_target` accepts `can_drop:`, `on_drag_move:` and `on_drop:`. Match a `GPUI::DragChannel` by identity in any window of the application, a `payload_kind:` by name, or a string by default. [RBS](../sig/drag.rbs) |
| `Interactivity` | Ruby | `on_file_drop_exit` | Use `ui.file_drop` to observe an external file drag leaving its target. [RBS](../sig/desktop.rbs) |
| `Interactivity` | Ruby | `on_any_mouse_up` | `ui.event_scope(bubble: [:release])` reports all buttons unless filtered. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Ruby | `occlude_mouse` | Set `hit_test: :occlude` on `ui.event_scope`. [RBS](../sig/event_scope.rbs) |
| `Interactivity` | Managed | `new`, `request_layout`, `prepaint`, `paint` | `GPUI::Interactivity.new(request_layout:, prepaint:)` takes a paint block. `ui.custom_element` schedules the three real GPUI phases. Return dimensions, pass a Ruby value into paint and draw through the bounded pen. [RBS](../sig/custom_element.rbs) |
| `Interactivity` | Ruby | `compute_style` | Read `GPUI::ComputedStyle` at layout, prepaint and paint. It owns resolved typography, geometry, border, fill, visibility, opacity, hover and active values exposed by the Ruby style system; it never borrows a Rust reference. [RBS](../sig/custom_element.rbs) |
| `Interactivity` | Ruby | `source_location` | `interactivity.source_location(:layout)`, `:prepaint` or `:paint` identifies the actual Ruby callback. `frame.source_location` identifies the current phase. A missing block has no location. [RBS](../sig/custom_element.rbs) |
| `Interactivity` | Ruby | `external_drag_payload` | Use `external_drag_payload:` on `ui.draggable` with a `GPUI::DragFile` array or a resolver returning files or `nil` when the platform requests export. The pinned native payload is file-only. A local object channel cannot be exported. [RBS](../sig/drag.rbs) |
| `Interactivity` | Ruby | `on_drag` | `ui.draggable` carries a string, a `GPUI::DragPayload` or an object with `channel:`. For `preview:` choose a caption, a composed `GPUI.drag_preview`, or an interactive preview with `interactive: true`. [RBS](../sig/drag.rbs) |
| `Interactivity` | Ruby | `on_aux_click` | Use `ui.auxiliary` without a drag source, or attach `on_aux_click:` or `on_aux_event:` to a drag source or target. The event reports the button, position, modifiers and click count. [RBS](../sig/drag.rbs) |
| `Interactivity` | Ruby | `on_click` | Use a `ui.button` block or `ui.div(on_click:)`. A clickable div has a passive face. [RBS](../sig/div.rbs) [RBS](../sig/gpui.rbs) |
| `Interactivity` | Ruby | `on_hover`, `hover_listener_mode` | `ui.button(on_hover:, hover_mode:)` yields entry and exit. Select `:modality` or `:independent`. [RBS](../sig/gpui.rbs) |
| `Interactivity` | Ruby | `tooltip`, `hoverable_tooltip`, `tooltip_show_delay` | Set `tooltip:` to text or `GPUI.tooltip(description:, delay_ms:, hoverable: true) { |body| ... }` for a panel with controls. Ordinary tips accept passive graphics, rich text and images. Keep buttons in hoverable tips. [RBS](../sig/tooltip.rbs) |
| `StatefulInteractiveElement` | Ruby | `external_drag_payload` | Use `external_drag_payload:` on `ui.draggable` with a `GPUI::DragFile` array or a resolver returning files or `nil` when the platform requests export. The pinned native payload is file-only. A local object channel cannot be exported. [RBS](../sig/drag.rbs) |
| `StatefulInteractiveElement` | Ruby | `on_drag` | `ui.draggable` carries a string, a `GPUI::DragPayload` or an object with `channel:`. For `preview:` choose a caption, a composed `GPUI.drag_preview`, or an interactive preview with `interactive: true`. [RBS](../sig/drag.rbs) |
| `StatefulInteractiveElement` | Ruby | `on_aux_click` | Use `ui.auxiliary` without a drag source, or attach `on_aux_click:` or `on_aux_event:` to a drag source or target. The event reports the button, position, modifiers and click count. [RBS](../sig/drag.rbs) |
| `StatefulInteractiveElement` | Ruby | `on_click` | Use a `ui.button` block or `ui.div(on_click:)`. A clickable div has a passive face. [RBS](../sig/div.rbs) [RBS](../sig/gpui.rbs) |
| `StatefulInteractiveElement` | Ruby | `on_hover`, `hover_listener_mode` | `ui.button(on_hover:, hover_mode:)` yields entry and exit. Select `:modality` or `:independent`. [RBS](../sig/gpui.rbs) |
| `StatefulInteractiveElement` | Ruby | `tooltip`, `hoverable_tooltip`, `tooltip_show_delay` | Set `tooltip:` to text or `GPUI.tooltip(description:, delay_ms:, hoverable: true) { |body| ... }` for a panel with controls. Ordinary tips accept passive graphics, rich text and images. Keep buttons in hoverable tips. [RBS](../sig/tooltip.rbs) |
| `StatefulInteractiveElement` | Ruby | `active`, `group_active` | Use `active:` or `group_active: [name, color]` on a button beneath a named `ui.div`. [RBS](../sig/gpui.rbs) [RBS](../sig/div.rbs) |
| `StatefulInteractiveElement` | Ruby | `focusable` | `ui.event_scope(key:, focusable: true, …)` creates a native focus target. [RBS](../sig/event_scope.rbs) |
| `StatefulInteractiveElement` | Ruby | `overflow_scroll`, `overflow_x_scroll`, `overflow_y_scroll`, `restrict_scroll_to_axis`, `track_scroll` | Set `axis: :both`, `:horizontal` or `:vertical` on `ui.scroll`. `restrict_scroll_to_axis:` and `handle:` control axis locking and measurements. [RBS](../sig/layout.rbs) [RBS](../sig/scroll_handle.rbs) |
| `StatefulInteractiveElement` | Ruby | `anchor_scroll` | Use `ui.scroll_anchor(handle.anchor)` around the target child. [RBS](../sig/scroll_handle.rbs) |
| `StatefulInteractiveElement` | Ruby | `aria_disabled` | Use `GPUI::Accessibility.node(role, disabled: true)` on a real or virtual node. GPUI 0.3.0 has no same-named setter, so the bridge uses AccessKit. `ui.button(disabled: true)` also suppresses activation. [RBS](../sig/gpui.rbs) [RBS](../sig/accessibility.rbs) |
| `StatefulInteractiveElement` | Ruby | `on_a11y_action` | `GPUI::Accessibility.node(requests:)` routes a typed request with `action`, `kind`, `data` and `target_id`; `actions:` accepts simpler handlers. Platform delivery depends on the active accessibility service. [RBS](../sig/accessibility.rbs) |
| `StatefulInteractiveElement` | Ruby | `a11y_synthetic_children` | Supply semantic `children:` with stable IDs, `active_child:` and focus or blur handlers. Virtual focus notifies the owner, not the OS keyboard. Nodes are flattened with parent indices, up to 65,536 per tree. [RBS](../sig/accessibility.rbs) |
| `StatefulInteractiveElement` | Ruby | `role`, `accessibility_id`, `aria_label`, `aria_description`, `aria_keyshortcuts`, `aria_active_descendant` | Use `GPUI::Accessibility.node(role, id:, label:, description:, keyshortcuts:, active_descendant:)`. Wrap content with `ui.accessible` or use a button’s `a11y:`. [RBS](../sig/accessibility.rbs) |
| `StatefulInteractiveElement` | Ruby | `aria_column_count`, `aria_column_index`, `aria_row_count`, `aria_row_index`, `aria_position_in_set`, `aria_size_of_set`, `aria_level` | Add `column_count:`, `column_index:`, `row_count:`, `row_index:`, `position_in_set:`, `size_of_set:` and `level:` to `GPUI::Accessibility.node`. [RBS](../sig/accessibility.rbs) |
| `StatefulInteractiveElement` | Ruby | `aria_min_numeric_value`, `aria_max_numeric_value`, `aria_numeric_value`, `aria_numeric_value_step`, `aria_value` | Supply `min:`, `max:`, `numeric_value:`, `step:` or `value:` on the typed semantic node. [RBS](../sig/accessibility.rbs) |
| `StatefulInteractiveElement` | Ruby | `aria_toggled`, `aria_selected`, `aria_expanded`, `aria_placeholder`, `aria_orientation` | Pass `toggled:`, `selected:`, `expanded:`, `placeholder:` and `orientation:` on `GPUI::Accessibility.node`. [RBS](../sig/accessibility.rbs) |

## [`list`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/list.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `list` | `ui.list(state: feed, item_key: key)` requests one root per record. Combine fields, controls, images and custom painting; nest `ui.scroll`, queries or other lists. Keep keys stable across reorders and give each mounted viewport its own handle. [RBS](../sig/lists.rbs) [RBS](../sig/list_state.rbs) [RBS](../sig/scroll_handle.rbs) |
| `List` | Ruby | `with_sizing_behavior` | Choose `sizing: :auto` or `:infer` with a height cap. [RBS](../sig/lists.rbs) |
| `ListState` | Ruby | `new`, `item_count`, `reset`, `reset_with_uniform_height`, `with_uniform_item_height` | `GPUI::ListState.new(count:)` tracks model size before the first draw. Reset measured or uniform rows without materializing all items. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `scroll_to`, `scroll_by`, `scroll_to_reveal_item`, `scroll_to_end` | Issue typed navigation requests, e.g. `state.scroll_to_reveal_item(index)` or `state.scroll_to_end`. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `splice` | Call `state.splice` with the replaced range and the new count. Update your underlying data first. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `splice_focusable` | Create a handle with `state.focus_handle`; pass it to `splice_focusable(range, [handle])`. Read `handle.index` and `focused?` or call `focus`. Boolean focus flags remain available. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `measure_all` | `state.measure_all` requests native measurement for the entire variable list, not just a preview batch. It is opt-in: keep the default lazy mode when a full traversal is unnecessary. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `remeasure`, `remeasure_items`, `set_item_measurement_readiness` | Invalidate all or selected measurements, or supply an item-readiness predicate. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `set_scroll_handler` | Set a state handler or the builder’s `on_scroll:` callback for visible ranges. [RBS](../sig/list_state.rbs) [RBS](../sig/lists.rbs) |
| `ListState` | Ruby | `bounds_for_item`, `item_is_above_viewport`, `item_is_below_viewport` | Use `state.observe_items(0...300, 500)` or ask for one row. `bounds_for_item`, `item_is_above_viewport` and `item_is_below_viewport` read observations; unavailable geometry is `nil`. Use `unobserve_items` or `clear_observations` when done. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `set_follow_mode`, `pause_following_tail`, `is_following_tail`, `is_scrolled_to_end` | Follow or pause the tail. Queries report the last native measurement or `nil` before observation. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `logical_scroll_top`, `viewport_bounds` | Read the measured top position or viewport on the mounted state. [RBS](../sig/list_state.rbs) |
| `ListState` | Ruby | `is_scrollbar_dragging`, `max_offset_for_scrollbar`, `scroll_px_offset_for_scrollbar`, `scrollbar_drag_ended`, `scrollbar_drag_started`, `set_offset_from_scrollbar` | Bracket a scrollbar drag and update its pixel offset. Readers use the latest native snapshot. [RBS](../sig/list_state.rbs) |

## [`surface`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/surface.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `surface` | Pass packed `nv12:` or a `GPUI::PixelBuffer` to `ui.surface`. Use `GPUI::PixelBuffer.from_planes` for padded luma and CbCr rows. `buffer.with_native` yields a reusable frame until its block exits on this thread. Native macOS windows use CoreVideo. TestPlatform and other platforms use a converted image. No raw pointers. [RBS](../sig/pixel_surface.rbs) |
| `Surface` | Ruby | `object_fit` | Set `fit:` and optional display `size:` independently of the source dimensions. [RBS](../sig/pixel_surface.rbs) |

## [`svg`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/svg.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `svg` | `ui.svg` reads a verified local file or resolves a symbol with `assets: provider`. Use `ui.svg_data` for inline markup. All sources share the SVG validation rules. [RBS](../sig/svg.rbs) [RBS](../sig/image_provider.rbs) |
| `Svg` | Ruby | `data` | Provide a self-contained SVG string to `ui.svg_data`. [RBS](../sig/svg.rbs) |
| `Svg` | Ruby | `external_path`, `path` | Use `ui.svg(path)` for a local file and `ui.svg(:mark, assets: provider)` for a named path or owned `GPUI::ImageAsset`. `ui.vector_image` supports the named source too. [RBS](../sig/svg.rbs) [RBS](../sig/image_provider.rbs) |
| `Svg` | Ruby | `with_transformation` | Set `rotation:`, `scale:`, `translate:` and `alpha:`. [RBS](../sig/svg.rbs) |
| `Svg` | Ruby | `with_timed_transformation` | Use `duration_ms:`, `from:` and a target pose or `spin:`. Give `easing:` a preset or live callable, then override `alpha_easing:`, `scale_easing:`, `translation_easing:` or `rotation_easing:` independently. [RBS](../sig/svg.rbs) |

## [`text`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/text.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Hidden | `__hash_text_macro_location_unstable_do_not_use` | Rust macro-internal hash; explicitly hidden and unstable. Pass a stable `id:` to `ui.text` instead of calling this helper. |
| `Text` | Ruby | `new`, `new_inaccessible`, `with_id`, `id`, `text` | `ui.text` accepts `id:` and `accessible:`. Use `Text#content` / `#id` to read the value and identity. [RBS](../sig/gpui.rbs) |
| `StyledText` | Ruby | `new`, `with_highlights`, `with_default_highlights`, `with_font_family_overrides`, `with_runs` | Use `ui.rich_text` or `ui.rich_text_layout` with `mode: :runs`, `:highlights` or `:default`. Add spans, then overlay `run`, `highlight` and `font_family` on exclusive UTF-8 byte ranges at grapheme boundaries. [RBS](../sig/rich_text.rbs) [RBS](../sig/text_layout.rbs) |
| `StyledText` | Ruby | `layout` | `ui.rich_text_layout` reports positions, line and hit measurements for the very same styled paragraph it paints. Pass `on_layout:` to read its `TextMetrics`. [RBS](../sig/text_layout.rbs) [RBS](../sig/rich_text.rbs) |
| `InteractiveText` | Ruby | `new`, `on_click`, `on_hover`, `tooltip` | `ui.interactive_text` combines `link` for activation with `span` for non-clickable ranges. Both accept `on_hover:` and `tooltip:` with text or `GPUI.tooltip` content. No URL opens automatically. [RBS](../sig/interactive_text.rbs) [RBS](../sig/tooltip.rbs) |
| `TextLayout` | Ruby | `bounds`, `len`, `line_height`, `text`, `wrapped_text` | `ui.text_layout` yields `TextMetrics` with `bounds`, `length` in bytes, `line_height`, `text`, and `wrapped_text`. [RBS](../sig/text_layout.rbs) |
| `TextLayout` | Ruby | `index_for_position`, `position_for_index` | During a layout callback, call `report.position_for_index(byte)` or `report.index_for_position(x, y)` directly. The latter returns the byte index and exactness. For later access, request `indices:` and `points:` in the builder. [RBS](../sig/text_layout.rbs) |
| `TextLayout` | Ruby | `line_layout_for_index`, `line_layouts` | In the callback use `report.line_layouts` or `report.line_layout_for_index(byte)` to read wrapped lines, metrics, fonts and glyph runs. Retain the owned `TextLine` results rather than the live query. [RBS](../sig/text_layout.rbs) |
| `TextLayout` | Ruby | `paint_background`, `paint_foreground` | Choose `paint: :both`, `:background`, `:foreground` or `:none` while measuring. [RBS](../sig/text_layout.rbs) |

## [`uniform_list`](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/uniform_list.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `uniform_list` | `ui.uniform_list(row_height: :auto, width_from_item: index, height: :auto, count: count)` measures a sample natively. Give each requested row one root. Nest `ui.scroll`, a query or another list. Use explicit dimensions to fix the viewport. [RBS](../sig/uniform.rbs) [RBS](../sig/lists.rbs) [RBS](../sig/scroll_handle.rbs) |
| `UniformList` | Ruby | `track_scroll`, `with_horizontal_sizing_behavior`, `with_sizing_behavior`, `with_width_from_item`, `y_flipped` | Use `track_scroll:`, `horizontal_sizing:`, `sizing:`, `width_from_item:` and `y_flipped:` on `ui.uniform_list`. [RBS](../sig/uniform.rbs) |
| `UniformList` | Ruby | `with_decoration` | Set `decoration:` to a drawing layer, a passive overlay, `GPUI::UniformListDecoration.interactive` for controls, or an array of these in back-to-front order. [RBS](../sig/uniform.rbs) |
| `UniformListDecoration` | Ruby | `compute` | `compute` receives the current native viewport, including the first frame. `GPUI::UniformListDecoration.interactive` builds controls using the measured visible range. Change state in actions, not while computing the layer. [RBS](../sig/uniform.rbs) |
| `UniformListScrollHandle` | Ruby | `new`, `scroll_to_bottom`, `scroll_to_item`, `scroll_to_item_with_offset`, `scroll_to_item_strict`, `scroll_to_item_strict_with_offset` | Use `GPUI::UniformListScrollHandle.new`, `scroll_to_bottom` or `scroll_to_item(index, strategy:, offset:, strict:)`. [RBS](../sig/uniform.rbs) |
| `UniformListScrollHandle` | Ruby | `is_scrollable`, `is_scrolled_to_end`, `y_flipped` | `scrollable?`, `scrolled_to_end?` and `y_flipped?` read real observations; unavailable values are `nil`. [RBS](../sig/uniform.rbs) |
| `UniformListScrollHandle` | Ruby | `logical_scroll_top_index` | `handle.logical_scroll_top_index` accounts for pending targets, measured offsets and flipped rows. Read the same index on `UniformListSnapshot` while building a decoration. No test-only engine call is required. [RBS](../sig/uniform.rbs) |
