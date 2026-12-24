# GPUI 0.3 → Ruby API map

This map answers one question for every public item of gpui 0.3.0: can a Ruby
application use it, and if not, why? The compiler lists the items on macOS
(rustdoc JSON). `script/api_map/linux.txt` adds, by hand, the items
found in GPUI's source that it compiles for Linux only. That list can miss some,
and items that exist only on Windows are not listed.

- An item the bridge uses needs no row. Read [coverage](coverage.md) for the
  Ruby entry points and [element methods](element-methods.md) for elements.
- Every other item needs a decision here, or the check fails.
- An item the bridge stops using also fails the check, even if every test passes.

In a source checkout, run `ruby script/api_map.rb`. After a GPUI update, create
the list again. The update names new items that a `*` row would decide unread:

```sh
cargo +nightly rustdoc --manifest-path ext/gpui/Cargo.toml -p gpui@0.3.0 --lib -- \
  -Z unstable-options --output-format json
ruby script/api_map.rb --update --rustdoc PATH/doc/gpui.json
```

The check reads the bridge source without comments and strings. A function must
be called, a variant must be named with its type and a field must be set or
read. It does not resolve types, so a method such as `size` can still count
because another type has one. It cannot tell whether a binding behaves well;
the tests and the limits in the coverage table remain the evidence for that.

Routes:

- **Ruby**: Ruby offers the same result under another name.
- **Shorthand**: repeats a value a Ruby option already takes. Size presets such
  as `m_4` or `rounded_tl_lg` follow this rule without a row.
- **Rust**: plumbing for Rust code: ownership, element authoring, rendering,
  platform implementations and tools for GPUI's own developers.
- **Mobile**: exists for touch devices this gem does not build for.
- **Omitted**: an application could use it, but Ruby does not offer it. The
  reason says why.

## Applications

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `App` | `get_menus`, `is_action_available`, `all_bindings_for_input`, `key_bindings` | Ruby | `GPUI::Commands#shortcuts` lists commands and `GPUI::Commands#menus` the menus; the application enables them itself |
| `App` | `cursor_hide_mode`, `is_cursor_visible` | Ruby | the application chose the mode with `GPUI::Desktop#cursor_hiding=` |
| `App` | `window_appearance` | Ruby | `on_appearance:` and `GPUI::Desktop#window_info` report the appearance of a window |
| `App` | `active_display`, `find_display` | Ruby | `GPUI::Desktop#displays` lists displays and `GPUI::Desktop#window_info` names the current one |
| `App` | `read_from_clipboard_async` | Ruby | `GPUI::Desktop#paste` replies to a block |
| `App` | `set_quit_mode` | Ruby | `on_reopen:` of `GPUI.windows` keeps the application running without windows on macOS, and `GPUI::Desktop#quit` ends it |
| `App` | `global`, `has_global`, `try_global`, `global_mut`, `set_global`, `remove_global`, `observe_global` | Ruby | keep shared values in `GPUI.state` |
| `App` | `set_http_client`, `http_client` | Ruby | use Ruby's HTTP libraries and `GPUI.tasks` |
| `App` | `app_path`, `path_for_auxiliary_executable` | Ruby | Ruby knows its own files; GPUI answers only inside a macOS application bundle |
| `App` | `set_prompt_builder`, `reset_prompt_builder` | Omitted | replaces every prompt, native ones included; draw your own dialog with `GPUI::Builder#anchored` |
| `App` | `active_drag_cursor_style` | Rust | reads back what `GPUI::Desktop#drag_cursor=` set |
| `App` | `restart`, `set_restart_path`, `set_restart_arguments`, `on_app_restart` | Omitted | GPUI ends the process at once and skips Ruby's shutdown |
| `App` | `is_screen_capture_supported`, `screen_capture_sources` | Omitted | recording the screen needs a permission and privacy design first |
| `App` | `update_jump_list`, `perform_dock_menu_action` | Omitted | Windows jump lists; this gem has no verified Windows build |
| `App` | `graphical_environment`, `request_windowing` | Omitted | switching between a display server and headless operation at run time; Ruby picks one at start |
| `App` | `on_memory_warning`, `on_app_lifecycle` | Mobile | sent by mobile systems only |
| `App` | `action_deprecation_messages`, `action_documentation`, `action_schema_by_name`, `action_schemas`, `all_action_names`, `build_action`, `clear_key_bindings`, `deprecated_actions_to_preferred_actions`, `keyboard_mapper` | Rust | registry of Rust action types; Ruby commands are named symbols |
| `App` | `asset_source`, `debug_state`, `fetch_asset`, `foreground_executor`, `get_name`, `init_colors`, `is_read_without_view`, `is_test`, `observe_new`, `observe_release_in`, `register_inspector_element`, `set_inspector_renderer`, `spawn_with_priority`, `subscribe`, `with_window` | Rust | entity, executor and inspector plumbing |
| `Application` | * | Rust | construction before the event loop starts; `GPUI.run` does it |
| `PlatformInfo` | * | Ruby | `GPUI::Desktop#platform` reports the system as text |
| `OperatingSystem` | * | Ruby | `GPUI::Desktop#platform` reports the system as text |
| `QuitMode` | * | Ruby | `on_reopen:` of `GPUI.windows` keeps the application running without windows on macOS, and `GPUI::Desktop#quit` ends it |
| `GraphicalEnvironment` | * | Omitted | see `App` |
| `WindowingRequest` | * | Omitted | see `App` |
| `ScreenCaptureSource` | * | Omitted | see `App` |
| `SourceMetadata` | * | Omitted | see `App` |
| `AppLifecyclePhase` | * | Mobile | sent by mobile systems only |

## Windows

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `Window` | `window_title` | Ruby | the application set it with `GPUI::Desktop#title=` |
| `Window` | `available_actions`, `bindings_for_action`, `bindings_for_action_in`, `bindings_for_action_in_context`, `highest_precedence_binding_for_action`, `highest_precedence_binding_for_action_in`, `highest_precedence_binding_for_action_in_context`, `is_action_available`, `is_action_available_in`, `possible_bindings_for_input`, `on_action_when` | Ruby | `GPUI::Commands#shortcuts` lists registered commands only; the bindings of an event scope are the Hash the application passed |
| `Window` | `has_pending_keystrokes`, `pending_input`, `set_pending_input_timeout_paused` | Ruby | `GPUI::Desktop#input_state` lists pending keys; a chord always expires after one second |
| `Window` | `last_input_was_touch` | Mobile | the Ruby targets have no touch input |
| `Window` | `paint_underline`, `paint_underline_with_exclusions`, `paint_strikethrough`, `paint_glyph`, `paint_emoji`, `paint_svg`, `paint_surface`, `paint_layer` | Omitted | not inside a canvas; text styles, `GPUI::Builder#svg` and `GPUI::Builder#surface` draw them as elements |
| `Window` | `inner_window_bounds` | Omitted | the bounds without the client frame on Linux; `GPUI::Desktop#window_info` reports the outer ones |
| `Window` | `client_inset` | Ruby | the application set it with `GPUI::Desktop#client_inset=` |
| `Window` | `can_preview_files` | Ruby | `GPUI::Desktop#preview_file` works on macOS and is ignored elsewhere |
| `Window` | `set_app_id` | Ruby | pass `app_id:` when the application starts |
| `Window` | `is_a11y_enabled` | Ruby | `GPUI::Desktop#window_info` |
| `Window` | `debug_a11y_tree_json` | Omitted | a debugging aid; use the system's accessibility inspector |
| `Window` | `set_rem_size`, `with_rem_size` | Omitted | Ruby styles use logical pixels, so changing the rem size would affect almost nothing |
| `Window` | `set_window_cursor_style`, `set_cursor_style` | Omitted | overrides every element; a Style `cursor:` applies to one element and its children without their own |
| `Window` | `capture_pointer`, `release_pointer`, `captured_hitbox` | Ruby | `capture: true` of `GPUI::Builder#interactive` keeps moves and the release while a button is held |
| `Window` | `disable_focus`, `focus_lost_restore_target` | Omitted | blocking every focus change; `GPUI::Desktop#blur` only drops the current one |
| `Window` | `keystroke_text_for` | Omitted | formats Rust key bindings; `GPUI::Commands#shortcuts` returns text already |
| `Window` | `replace_root`, `toggle_inspector`, `is_inspector_picking`, `with_inspector_state`, `insert_inspector_hitbox` | Rust | root entity and inspector plumbing |
| `Window` | `capture_long_press`, `has_long_press_capture`, `dismiss_virtual_keyboard`, `insets`, `fully_visible_bounds`, `visual_viewport_bounds`, `set_touch_prediction_enabled`, `touch_prediction_enabled` | Mobile | touch gestures, soft keyboard and screen insets |
| `Window` | `compute_layout`, `content_mask`, `current_view`, `defer_draw`, `dispatch_event`, `element_offset`, `get_asset`, `handler_for`, `insert_hitbox`, `insert_window_control_hitbox`, `invalidate_character_coordinates`, `layout_bounds`, `listener_for`, `observe_global`, `on_key_event`, `pixel_snap`, `pixel_snap_bounds`, `pixel_snap_f64`, `pixel_snap_point`, `request_autoscroll`, `request_keyed_measured_layout`, `request_measured_layout`, `set_focus_handle`, `set_key_context`, `set_tooltip`, `set_view_id`, `spawn_with_priority`, `subscribe`, `take_autoscroll`, `transact`, `underline_bounds`, `use_asset`, `use_state`, `with_absolute_element_offset`, `with_element_namespace`, `with_element_offset`, `with_image_cache`, `with_optional_element_state`, `with_tab_group`, `with_text_style` | Rust | used while an element is laid out or painted; Ruby describes elements and `GPUI::Builder#custom_element` covers measuring and painting |
| `WindowKind` | `AnchoredPopup` | Omitted | GPUI 0.3.0 rejects it on macOS; use `GPUI::Builder#anchored` |
| `PopupOptions` | * | Omitted | see `WindowKind` |
| `PopupConstraintAdjustment` | * | Omitted | see `WindowKind` |
| `WindowBackgroundAppearance` | `MicaBackdrop`, `MicaAltBackdrop` | Omitted | Windows 11 materials; this gem has no verified Windows build |
| `SystemWindowTabController` | * | Rust | GPUI's own tab bookkeeping; Ruby has `GPUI::Desktop#tabs` and `GPUI::Desktop#merge_windows` |
| `WindowHandle` | * | Rust | typed handles; Ruby callbacks belong to their window |
| `AnyWindowHandle` | * | Rust | typed handles; Ruby callbacks belong to their window |
| `WindowInsets` | * | Mobile | safe areas and the soft keyboard |
| `PromptButton` | * | Rust | a query on a value Ruby created with `GPUI::Desktop#prompt` |
| `PromptHandle` | * | Rust | drawing a prompt from Rust |
| `Tiling` | * | Omitted | which edges touch another window, for applications that draw their own frame on Linux |
| `DisplayChanges` | * | Ruby | `on_system_event:` reports `:displays`; ask `GPUI::Desktop#displays` for the new list |
| `DisplayEvent` | * | Ruby | `on_system_event:` reports `:displays`; ask `GPUI::Desktop#displays` for the new list |
| `PlatformDisplay` | * | Ruby | `GPUI::Desktop#displays` |
| `NativeView` | * | Rust | embedding from Rust; Ruby has `GPUI::Builder#native_view` |

## Style and layout

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `Styled` | `cursor_alias`, `cursor_context_menu`, `cursor_copy`, `cursor_crosshair`, `cursor_default`, `cursor_e_resize`, `cursor_ew_resize`, `cursor_grab`, `cursor_grabbing`, `cursor_move`, `cursor_n_resize`, `cursor_nesw_resize`, `cursor_no_drop`, `cursor_not_allowed`, `cursor_ns_resize`, `cursor_nwse_resize`, `cursor_s_resize`, `cursor_text`, `cursor_vertical_text`, `cursor_w_resize` | Ruby | Style `cursor:` |
| `Styled` | `aspect_square` | Shorthand | Style `aspect_ratio: 1` |
| `Styled` | `border_dashed`, `border_x`, `border_y` | Ruby | Style `border_style:` and one width for each side |
| `Styled` | `rounded_b`, `rounded_l`, `rounded_r`, `rounded_t` | Shorthand | Style radii for two corners |
| `Styled` | `content_around`, `content_between`, `content_center`, `content_end`, `content_evenly`, `content_start`, `content_stretch`, `content_normal` | Ruby | Style `align_content:`; leaving it out is normal |
| `Styled` | `self_baseline`, `self_center`, `self_end`, `self_flex_end`, `self_flex_start`, `self_start`, `self_stretch` | Ruby | Style `align_self:` |
| `Styled` | `flex_col_reverse`, `flex_row_reverse` | Ruby | Style `reverse: true` |
| `Styled` | `flex_auto`, `flex_initial` | Shorthand | Style `grow:`, `flex_shrink:` and `flex_basis:` |
| `Styled` | `col_end_auto`, `col_start_auto`, `row_end_auto`, `row_start_auto` | Shorthand | leave the grid line out |
| `Styled` | `col_span_full`, `row_span_full` | Shorthand | Style `column_start: 1, column_end: -1` |
| `Styled` | `grid_cols_max_content`, `grid_cols_min_content`, `grid_rows_max_content`, `grid_rows_min_content` | Ruby | Style `grid_column_min:` and `grid_row_min:` |
| `Styled` | `overflow_x_hidden`, `overflow_y_hidden` | Ruby | Style `overflow_x:` and `overflow_y:` |
| `Styled` | `text_decoration_color`, `text_decoration_solid`, `text_decoration_wavy` | Ruby | Style `decoration_color:` and `decoration_style:` |
| `Styled` | `text_ellipsis_middle`, `text_ellipsis_start` | Ruby | Style `truncate: :middle` and `:start` |
| `Styled` | `debug`, `debug_below` | Rust | outlines for GPUI's developers, only in debug builds |
| `Style` | * | Ruby | `GPUI::Style` sets these through the element methods |
| `StyleRefinement` | * | Ruby | `GPUI::Style` sets these through the element methods |
| `AlignContent` | * | Shorthand | differ from start and end only in a reversed container |
| `AlignItems` | * | Shorthand | differ from start and end only in a reversed container |
| `Display` | * | Ruby | rows, columns, grids and `GPUI::Builder#div` |
| `FlexWrap` | * | Ruby | Style `wrap:` |
| `AbsoluteLength` | * | Rust | conversion helper |
| `Hsla` | * | Rust | color arithmetic; Ruby colors are #RRGGBB or #RRGGBBAA |
| `Rgba` | * | Rust | color arithmetic; Ruby colors are #RRGGBB or #RRGGBBAA |
| `Background` | * | Rust | a query on a value Ruby created |
| `Colors` | * | Ruby | `GPUI::Theme` holds an application's colors |
| `DefaultColors` | * | Ruby | `GPUI::Theme` holds an application's colors |

## Text

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `TextSystem` | `typographic_bounds`, `bounding_box`, `baseline_offset`, `layout_width`, `ch_width` | Ruby | `GPUI::Desktop#font_metrics`, `GPUI::Desktop#measure_text` and `GPUI::Builder#text_layout` |
| `TextSystem` | `prewarm_fonts` | Omitted | a start-up optimization; GPUI finds fonts when it first draws them |
| `WindowTextSystem` | * | Ruby | `GPUI::Desktop#measure_text` and `GPUI::Builder#text_layout` |
| `TextStyle` | `line_height_in_pixels` | Rust | conversion helper |
| `FontMetrics` | * | Omitted | underline placement and glyph boxes; `GPUI::Desktop#font_metrics` reports heights and widths |
| `FontFeatures` | * | Ruby | Style `font_features: { calt: false }` |
| `FontFallbacks` | * | Rust | a query on a value Ruby created |
| `Font` | * | Shorthand | Style `weight: :bold` |
| `FontStyle` | * | Omitted | a slanted upright face; Style has `italic:` |
| `FontWeight` | * | Rust | the list of named weights |
| `HighlightStyle` | * | Ruby | give the span a lighter color |
| `TextOverflow` | * | Ruby | Style `truncate:` |
| `LineLayout` | * | Ruby | `GPUI::Builder#text_layout` answers position queries |
| `WrappedLineLayout` | * | Ruby | `GPUI::Builder#text_layout` answers position queries |
| `LineWrapper` | * | Rust | line breaking inside GPUI |
| `Boundary` | * | Rust | line breaking inside GPUI |
| `IndentAdjustment` | * | Rust | line breaking inside GPUI |
| `MissingGlyph` | * | Rust | which kind of fallback GPUI wanted; `on_missing_text:` reports the characters |
| `FallbackFontClass` | * | Rust | which kind of fallback GPUI wanted; `on_missing_text:` reports the characters |
| `ShapedGlyphs` | * | Rust | glyph buffers |
| `ShapedLine` | * | Rust | glyph buffers |
| `ShapedLineCursor` | * | Rust | glyph buffers |

## Drawing, images and animation

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `PathBuilder` | `add_polygon` | Ruby | `GPUI::Drawing#polygon` |
| `PathBuilder` | `relative_arc_to` | Ruby | add the current position and call `GPUI::Path::Builder#arc_to` |
| `StyledImage` | `image_style` | Rust | Rust accessor behind `GPUI::Builder#image` |
| `Svg` | `path`, `external_path` | Ruby | `GPUI::Builder#svg` reads files |
| `SvgRenderer` | * | Rust | rasterizing outside an element |
| `SvgSize` | * | Rust | rasterizing outside an element |
| `ImageFormat` | `Tiff`, `Ico`, `Pnm` | Omitted | Ruby accepts PNG, JPEG, GIF, BMP and WebP |
| `ImageFormat` | `Svg` | Ruby | `GPUI::Builder#svg_data` |
| `ImageFormat` | `extension`, `mime_type`, `from_mime_type` | Rust | names for a format |
| `Image` | * | Rust | asset plumbing behind `GPUI::ImageStore` |
| `RenderImage` | * | Rust | asset plumbing behind `GPUI::ImageStore` |
| `ImageCacheItem` | * | Rust | asset plumbing behind `GPUI::ImageStore` |
| `ImageCacheError` | * | Rust | `GPUI::ImageStore` reports a failed entry with its message |
| `Animation` | * | Ruby | `GPUI::Animation#repeat_synced` keeps repeated animations in step |
| `AnimationPhase` | * | Rust | interpolation helper; Ruby computes the value in its block |
| `SpringConfig` | * | Rust | solver internals of `GPUI::Builder#spring` |
| `SpringState` | * | Rust | solver internals of `GPUI::Builder#spring` |
| `SpriteAnimationId` | * | Rust | renderer handle |
| `TransformationMatrix` | * | Rust | renderer matrix; SVG transforms take plain numbers |

## Input and events

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `InteractiveElement` | `on_scroll_wheel` | Ruby | deprecated name of the wheel handler, `on_wheel:` |
| `Interactivity` | * | Rust | state behind the element methods |
| `ClickEvent` | `position`, `mouse_position`, `first_focus` | Omitted | a click has no position in Ruby; `GPUI::Builder#interactive` reports it with each press |
| `ClickEvent` | * | Ruby | the block argument of `GPUI::Builder#button` and `on_click:` of `GPUI::Builder#div` |
| `MouseDownEvent` | * | Ruby | `first_mouse` and `click_count` of the press event |
| `MouseUpEvent` | * | Ruby | `click_count` of the release event |
| `ScrollDelta` | * | Ruby | wheel events report pixels |
| `FocusHandle` | * | Ruby | `GPUI::Desktop#focus` and `GPUI::Desktop#blur` move the focus; `focus_in` and `focus_out` of `GPUI::Builder#event_scope` report it |
| `FocusId` | * | Ruby | `GPUI::Desktop#focus` and `GPUI::Desktop#blur` move the focus; `focus_in` and `focus_out` of `GPUI::Builder#event_scope` report it |
| `FocusOutEvent` | * | Rust | the handle that lost focus; Ruby names controls by focus_key and reports focus_out on a scope |
| `Keystroke` | * | Ruby | key events carry the key and its modifiers |
| `KeystrokeEvent` | * | Ruby | key events carry the key and its modifiers |
| `Modifiers` | * | Ruby | events and `GPUI::Desktop#input_state` report each modifier; pointer and click events leave out `fn` |
| `InputPreference` | * | Rust | how GPUI chooses between text input and bindings |
| `KeyBinding` | * | Ruby | `bindings:` of `GPUI::Builder#event_scope` and `GPUI::Commands#register` |
| `KeybindingKeystroke` | * | Rust | layout mapping of Rust key bindings |
| `KeyBindingContextPredicate` | * | Ruby | a scope limits its own bindings |
| `KeyContext` | * | Ruby | `key_context:` of `GPUI::Builder#event_scope` |
| `Keymap` | * | Rust | GPUI's binding table; Ruby lists its own with `GPUI::Commands#shortcuts` |
| `PendingInputStatus` | * | Ruby | `GPUI::Desktop#input_state` lists pending keys |
| `PendingInputTimeoutStatus` | * | Rust | a chord always expires after one second |
| `FileDropEvent` | * | Ruby | `GPUI::Builder#file_drop` reports the dropped files |
| `AnyDrag` | * | Rust | drag state behind `GPUI::Builder#draggable` |
| `AnyTooltip` | * | Rust | tooltip state behind `tooltip:` |
| `MenuItem` | `SystemMenu` | Ruby | `GPUI::Menu#services` |
| `MenuItem` | `is_checked`, `is_disabled` | Rust | reads back what the application declared |
| `OsMenu` | * | Ruby | `GPUI::Menu#services` |
| `OwnedMenuItem` | * | Rust | a copy of the menus for platform code |
| `OwnedOsMenu` | * | Rust | a copy of the menus for platform code |
| `Action` | * | Rust | trait of Rust actions; Ruby has `GPUI::ScopeAction` |
| `ActionBuildError` | * | Rust | trait of Rust actions; Ruby has `GPUI::ScopeAction` |
| `ClipboardItem` | * | Rust | Rust conversions; Ruby has `GPUI::Desktop#copy` and `GPUI::Desktop#paste_metadata` |
| `ClipboardString` | * | Rust | Rust conversions; Ruby has `GPUI::Desktop#copy` and `GPUI::Desktop#paste_metadata` |
| `ClipboardReadError` | * | Rust | web clipboard permissions |
| `ScrollHandle` | `bottom_item`, `top_item` | Ruby | `GPUI::ScrollHandle#top_item` and `GPUI::ScrollHandle#bottom_item` |
| `DeferredScrollToItem` | * | Rust | list state behind `GPUI::UniformListScrollHandle` |
| `UniformListScrollState` | * | Rust | list state behind `GPUI::UniformListScrollHandle` |
| `ListMeasuringBehavior` | * | Ruby | full measurement of `GPUI::Builder#list` |
| `Anchored` | * | Ruby | `fit:` of `GPUI::Builder#anchored` |
| `AnchoredFitMode` | * | Ruby | `fit:` of `GPUI::Builder#anchored` |
| `Anchor` | * | Omitted | two types: a corner, chosen by `anchor:` of `GPUI::Builder#anchored`, and the screen edge of a layer shell window, which is fixed |

## Touch

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `GestureKinds` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `GestureTuning` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `PlatformGestures` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `ScrollPhysics` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `ScrollSource` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `TouchClickEvent` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `TouchEvent` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `TextInputAction` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `TextInputConfiguration` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `TextInputStateChange` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |
| `Autocapitalize` | * | Mobile | touch gestures, soft keyboard or momentum on touch screens |

## Rust plumbing

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `(types)` | * | Rust | a type needs no Ruby class of its own; the rows of this map decide its members, and an update names new types |
| `(re-exported)` | * | Rust | names from other crates and derive macros |
| `(free)` | * | Rust | an update names new ones; constants, constructors and helpers for Rust code; Ruby writes colors as text and lengths as numbers |
| `Context` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `Entity` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `EntityId` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `WeakEntity` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `AnyEntity` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `AnyWeakEntity` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `AnyView` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `View` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `VisualContext` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `AsyncApp` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `AsyncWindowContext` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `BorrowAppContext` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `UpdateGlobal` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `ReadGlobal` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `Reservation` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `BackgroundExecutor` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `ForegroundExecutor` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `FutureExt` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `Scope` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `FluentBuilder` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `_` | * | Rust | entities, contexts and executors; Ruby has `GPUI.state`, `GPUI.tasks` and blocks |
| `Element` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `AnyElement` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `IntoElement` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `ElementId` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `Hitbox` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `HitboxId` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `HitboxBehavior` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `DispatchPhase` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `EntityInputHandler` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `InputHandler` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `InputEvent` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `AsKeystroke` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `ContentMask` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `DivInspectorState` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `Inspector` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `InspectorElementId` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `InspectorElementPath` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `FunctionReflection` | * | Rust | element authoring; Ruby has `GPUI::Builder#custom_element` |
| `Along` | * | Rust | geometry arithmetic |
| `Axis` | * | Rust | geometry arithmetic |
| `Bounds` | * | Rust | geometry arithmetic |
| `Corners` | * | Rust | geometry arithmetic |
| `DevicePixels` | * | Rust | geometry arithmetic |
| `IsZero` | * | Rust | geometry arithmetic |
| `Pixels` | * | Rust | geometry arithmetic |
| `Point` | * | Rust | geometry arithmetic |
| `Rems` | * | Rust | geometry arithmetic |
| `ScaledPixels` | * | Rust | geometry arithmetic |
| `Size` | * | Rust | geometry arithmetic |
| `AtlasKey` | * | Rust | scene, glyph atlas and shader data |
| `AtlasTextureKind` | * | Rust | scene, glyph atlas and shader data |
| `AtlasTile` | * | Rust | scene, glyph atlas and shader data |
| `GlyphRasterData` | * | Rust | scene, glyph atlas and shader data |
| `MonochromeSprite` | * | Rust | scene, glyph atlas and shader data |
| `PolychromeSprite` | * | Rust | scene, glyph atlas and shader data |
| `SubpixelSprite` | * | Rust | scene, glyph atlas and shader data |
| `PaddedBool32` | * | Rust | scene, glyph atlas and shader data |
| `PaintNativeView` | * | Rust | scene, glyph atlas and shader data |
| `PaintSurface` | * | Rust | scene, glyph atlas and shader data |
| `PaintedPath` | * | Rust | scene, glyph atlas and shader data |
| `PathCurve` | * | Rust | scene, glyph atlas and shader data |
| `PathPaint` | * | Rust | scene, glyph atlas and shader data |
| `PathTile` | * | Rust | scene, glyph atlas and shader data |
| `Primitive` | * | Rust | scene, glyph atlas and shader data |
| `PrimitiveBatch` | * | Rust | scene, glyph atlas and shader data |
| `Quad` | * | Rust | scene, glyph atlas and shader data |
| `RenderGlyphParams` | * | Rust | scene, glyph atlas and shader data |
| `RenderImageParams` | * | Rust | scene, glyph atlas and shader data |
| `Scene` | * | Rust | scene, glyph atlas and shader data |
| `Shadow` | * | Rust | scene, glyph atlas and shader data |
| `Underline` | * | Rust | scene, glyph atlas and shader data |
| `A11yCallbacks` | * | Rust | implemented by a platform backend, not called by applications |
| `Platform` | * | Rust | implemented by a platform backend, not called by applications |
| `PlatformAtlas` | * | Rust | implemented by a platform backend, not called by applications |
| `PlatformInput` | * | Rust | implemented by a platform backend, not called by applications |
| `PlatformInputHandler` | * | Rust | implemented by a platform backend, not called by applications |
| `PlatformKeyboardMapper` | * | Rust | implemented by a platform backend, not called by applications |
| `PlatformTextSystem` | * | Rust | implemented by a platform backend, not called by applications |
| `PlatformWindow` | * | Rust | implemented by a platform backend, not called by applications |
| `FrameRequestSource` | * | Rust | implemented by a platform backend, not called by applications |
| `RequestFrameOptions` | * | Rust | implemented by a platform backend, not called by applications |
| `SerializedTaskTiming` | * | Rust | profiler records |
| `SerializedThreadTaskTimings` | * | Rust | profiler records |

## Found by use, not by name

The bridge has a word of the same name for these, but does not use the GPUI item.

| Owner | Names | Route | Ruby counterpart or reason |
| --- | --- | --- | --- |
| `AnchoredPositionMode` | `Local`, `Window` | Ruby | `GPUI::Builder#anchored` takes `position_mode:`; the bridge deserializes the variants |
| `App` | `observe` | Rust | entities; Ruby has `GPUI::State` |
| `Asset` | `Source`, `Output` | Rust | asset loading in Rust; Ruby has `GPUI::ImageProvider` |
| `AssetSource` | `list` | Rust | asset loading in Rust; Ruby has `GPUI::ImageRegistry` |
| `AvailableSpace` | `min_size`, `MaxContent`, `MinContent` | Rust | layout input for custom element code; Ruby measures with a definite size |
| `ClipboardEntry` | `String` | Ruby | `GPUI::Desktop#copy` and `GPUI::Desktop#paste` |
| `Decorations` | `Client`, `Server` | Omitted | tells an application whether the system accepted `GPUI::Desktop#decorations=`; not reported yet |
| `DefaultAppearance` | `Dark`, `Light` | Rust | GPUI's own fallback colors; Ruby has `GPUI::Theme` |
| `Deferred` | `priority` | Ruby | `GPUI::Builder#deferred` takes `priority:` |
| `Edges` | `auto`, `zero` | Shorthand | margins of `:auto` or 0 |
| `Fill` | `Color` | Rust | the only variant; a `Background` converts into it |
| `GridLocation` | `column` | Ruby | Style `column_start:`, `column_end:` and `column_span:` |
| `GridPlacement` | `Auto`, `Line`, `Span` | Ruby | Style `column_start:`, `column_span:` and their row forms |
| `Half` | `half` | Rust | arithmetic |
| `ImageSource` | `Image`, `Render` | Ruby | `GPUI::Builder#image_bytes`, through a custom source that keeps the cache |
| `KeyboardButton` | `Enter`, `Space` | Omitted | `GPUI::ClickEvent#keyboard` does not tell which of the two keys caused the click |
| `LineFragment` | `Element`, `Text` | Rust | input of GPUI's line wrapper |
| `LinearColorStop` | `percentage` | Ruby | `start:` and `stop:` of a gradient |
| `Menu` | `owned` | Rust | a copy for platform code |
| `MenuItem` | `owned`, `Action`, `Separator`, `Submenu` | Ruby | `GPUI::Menu#item`, `GPUI::Menu#separator` and `GPUI::Menu#submenu` use the constructors |
| `MouseMoveEvent` | `dragging` | Ruby | `GPUI::PointerEvent#button` of a move |
| `Overflow` | `Clip`, `Scroll` | Ruby | `GPUI::Builder#scroll`; Style `overflow:` covers hidden and visible |
| `PaintQuad` | `border_widths` | Omitted | canvas boxes have no border; stroke a path |
| `PathBuilder` | `translate` | Shorthand | add the offset to the coordinates |
| `PlatformTarget` | `Native`, `Web` | Rust | this gem builds for native targets only |
| `SerializedLocation` | `column`, `file` | Rust | profiler output |
| `SpringTarget` | `Output`, `resolve`, `target` | Rust | trait behind springs; Ruby has `GPUI::Builder#with_spring` |
| `Styled` | `hidden` | Shorthand | leave the element out of the frame; `visible: false` keeps its space |
| `Styled` | `max_size`, `min_size` | Shorthand | Style `min_width:`, `min_height:`, `max_width:` and `max_height:` |
| `Styled` | `text_align`, `text_overflow` | Ruby | Style `text_align:` and `truncate:` |
| `Subscription` | `join` | Rust | ownership of callbacks |
| `SurfaceSource` | `Surface` | Ruby | `GPUI::Builder#surface` |
| `SystemMenuType` | `Services` | Ruby | `GPUI::Menu#services` |
| `TextStyle` | `highlight` | Ruby | `GPUI::Builder#rich_text` spans |
| `TextSystem` | `em_width` | Ruby | `GPUI::FontMetrics#em_width` reports the advance instead of the glyph's box |
| `Transformation` | `translate` | Ruby | `GPUI::Builder#svg` transformations |
| `TruncateFrom` | `Middle`, `Start` | Ruby | Style `truncate: :middle` and `truncate: :start` |
| `Visibility` | `Visible` | Ruby | Style `visible: true` |
| `Window` | `blur` | Ruby | `GPUI::Desktop#blur` focuses the window itself, so its shortcuts keep working |
| `Window` | `dispatch_keystroke` | Omitted | types a key as if the user had; tests have `GPUI::Testing::Driver#keystroke` |
| `Window` | `is_minimizable`, `is_resizable` | Ruby | the application chose them in `GPUI::WindowFeatures` and `resizable:` |
| `Window` | `observe`, `root` | Rust | entities and root views |
| `Window` | `visibility` | Ruby | `on_visibility:` reports each change |
| `Window` | `window_bounds` | Omitted | the size a maximized window returns to; `GPUI::Desktop#window_state` saves it on macOS, and `GPUI::Desktop#window_info` reports current bounds only |
| `WindowParams` | `icon` | Rust | what GPUI hands to a platform; see `WindowOptions` |
| `WindowOptions` | `icon` | Omitted | the X11 window icon; a desktop entry supplies one |
| `App` | `shutdown` | Rust | GPUI calls it when the application ends; `GPUI::Desktop#quit` starts that |
| `Window` | `window_decorations` | Omitted | whether the system accepted `GPUI::Desktop#decorations=`; not reported yet |
| `Window` | `set_exclusive_edge` | Omitted | layer shell windows use a fixed edge; Wayland cannot be tried on the development machine |
| `WindowButtonLayout` | `linux_default` | Rust | a fallback layout; `GPUI::Desktop#platform` reports the one in use |
| `WindowVisibility` | `Hidden`, `Visible` | Ruby | `on_visibility:` receives `false` or `true` |
| `KeyboardInteractivity` | `Exclusive`, `OnDemand` | Omitted | layer shell windows take no keyboard input |
| `Layer` | `Background`, `Bottom`, `Overlay`, `Top` | Omitted | layer shell windows use GPUI's default layer |
| `LayerShellOptions` | `anchor`, `margin`, `namespace`, `keyboard_interactivity`, `exclusive_edge`, `exclusive_zone`, `layer` | Omitted | layer shell windows sit at the bottom of the screen with a fixed margin and no keyboard input; `GPUI::Desktop#exclusive_zone=` changes the zone later |
| `PopupAnchor` | * | Omitted | popup windows; GPUI 0.3.0 rejects them on macOS. `GPUI::Builder#anchored` draws inside the window |
| `PopupGravity` | * | Omitted | popup windows; GPUI 0.3.0 rejects them on macOS. `GPUI::Builder#anchored` draws inside the window |
