# GPUI element coverage

**All 14 modules now have directly usable Ruby primitives** (14 direct, 0 partial, 0 internal, 0 missing).
This is a module count, not operation parity. See the [upstream operation guide](element-methods.md) and [additional crate declarations](element-crate.md). The matrix compares the
[upstream snapshot at 3a887c8](https://github.com/zed-industries/gpui/tree/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements)
to this checkout, which builds against
[gpui 0.3.0](https://docs.rs/crate/gpui/0.3.0/source/src/elements/).
The snapshot is fixed for reproducibility; it is not a claim about a moving branch.
The [example sources](../examples/CATALOG.md) are pinned separately at
[6aa42c9](https://github.com/zed-industries/gpui/tree/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples);
their element declaration inventory matches this one.

- **Direct** means you can use the primitive from a builder, within the limits listed below.
- **Partial** means only a specialized adapter or a different rendering path is available.
- **Internal** would mean other widgets use it but you cannot call it. **Missing** would mean no corresponding implementation.

The Ruby column names `GPUI::Builder` methods with RBS signatures. The Rust
column names representative code in `ext/gpui/src/`. Tests are relative to `test/`.

| Module | Exposure | Builder | Rust witness | Test | What you can do and where it stops |
| --- | --- | --- | --- | --- | --- |
| `anchored` | direct | `anchored` | `layers.rs:anchored()` | `layers_test.rb`, `native_layers_test.rb` | Place a child locally or in window space. Snap, switch, attach to a rectangle and choose uniform or per-edge margins. |
| `animation` | direct | `with_animation`, `with_animations`, `with_spring`, `fade`, `sprite`, `spring`, `spring_phase`, `opacity_sequence` | `motion.rs:.with_animation(`, `motion.rs:.with_animations(`, `motion.rs:.with_spring(` | `native_motion_test.rb`, `motion_test.rb`, `native_frames_test.rb`, `native_animated_content_test.rb` | Style tracks, one-time child transforms, live callable easing, frame builders with controls, FPS or steps, and spring retargeting. |
| `canvas` | direct | `canvas`, `measured_canvas` | `drawing.rs:canvas(`, `drawing_hooks.rs:canvas(` | `native_layers_test.rb`, `native_measured_children_test.rb`, `surface_caption_test.rb`, `surface_path_test.rb` | Draw reusable paths, continuous dashes and clipped labels in fixed scenes or use native prepaint and paint bounds with a Ruby value between phases, including inside a row or query. |
| `container_query` | direct | `container_query` | `container_query.rs:gpui::container_query(` | `container_query_test.rb`, `native_lazy_test.rb`, `native_measured_children_test.rb` | Compose siblings, editable controls and measured graphics in the allocated space. Use `fractional: true` for subpixel values. |
| `deferred` | direct | `deferred` | `layers.rs:deferred(` | `layers_test.rb` | Defer painting a child at priority 0–65535. |
| `div` | direct | `div`, `row`, `column`, `grid` | `div.rs:gpui::div().block()`, `div.rs:.with_dynamic_prepaint_order(`, `div.rs:.on_children_prepainted(`, `lib.rs:grid::container(`, `grid.rs:.grid_cols(`, `grid.rs:.grid_rows(` | `div_test.rb`, `native_layers_test.rb`, `native_image_provider_test.rb`, `surface_grid_test.rb`, `surface_card_test.rb`, `surface_brush_test.rb` | Groups, clickable cards with independent controls, native grid placement, gradients, shadows and shared image providers. Observe bounds or reorder prepaint independently of paint order. |
| `image_cache` | direct | `image_cache` | `image_cache.rs:gpui::image_cache(Retained(id))`, `image_cache.rs:RetainAllImageCache::new(cx)`, `image_store.rs:cache.load(resource, window, cx)` | `image_cache_test.rb`, `native_cache_test.rb`, `native_image_provider_test.rb` | Retain or bound images by subtree, load explicit assets, observe pixels and evict entries. Each mounted store belongs to one window. |
| `img` | direct | `img`, `image`, `image_bytes`, `image_status`, `gif`, `image_content`, `cached_image` | `image_media.rs:img(path.clone())`, `image_media.rs:Image::from_bytes(`, `image_media.rs:.with_loading(`, `image_media.rs:.with_fallback(`, `image_media.rs:.object_fit(`, `image_media.rs:.grayscale(` | `native_media_test.rb`, `native_bytes_test.rb`, `ports_media_test.rb`, `native_image_registry_test.rb` | Use files, registered loaders, named assets or owned bytes. Share image treatments, compose loading and retry controls and reuse decoded frames. |
| `interactivity` | direct | `event_scope`, `custom_element`, `interactive`, `div`, `button`, `tab_group`, `accessible`, `scroll`, `scroll_anchor`, `draggable`, `drop_target`, `file_drop`, `auxiliary` | `event_scope.rs:.capture_any_mouse_down(`, `custom_element.rs:.request_layout(`, `accessibility.rs:.aria_description(`, `scroll_handle.rs:.track_scroll(`, `tooltip.rs:.hoverable_tooltip(` | `native_events_test.rb`, `native_custom_test.rb`, `native_a11y_test.rb`, `native_scroll_test.rb`, `native_drag_test.rb`, `native_tips_test.rb`, `native_semantics_test.rb`, `native_payload_test.rb`, `native_drag_channel_test.rb`, `native_scope_actions_test.rb`, `native_computed_style_test.rb`, `native_hover_content_test.rb`, `native_accessible_requests_test.rb` | Listen in either propagation phase, dispatch typed actions, group local drag channels, handle auxiliary clicks and expose semantic children. |
| `list` | direct | `list` | `lists.rs:list(state,` | `native_list_test.rb`, `native_lazy_test.rb`, `native_list_focus_test.rb` | Reorder keyed records, track focus and visibility, opt into full measurement or observe selected ranges while keeping the feed lazy. |
| `surface` | direct | `surface` | `pixel_surface.rs:gpui::surface(`, `pixel_surface.rs:gpui::img(`, `pixel_surface.rs:.object_fit(` | `native_media_test.rb`, `pixel_surface_test.rb`, `native_pixel_buffer_test.rb` | Display packed or padded, owned NV12 frames with independent size and fit. Native macOS windows use CoreVideo. TestPlatform and other platforms use an image fallback. |
| `svg` | direct | `svg`, `svg_data`, `vector_image`, `sprite` | `lib.rs:svg()`, `svg_transform.rs:.with_transformation(`, `svg_transform.rs:.with_timed_transformation(` | `native_media_test.rb`, `sprite_test.rb`, `native_pixel_buffer_test.rb` | Resolve a named asset, file or inline SVG and animate transforms with per-channel easing. `vector_image` parses a restricted shape subset. |
| `text` | direct | `text`, `rich_text`, `interactive_text`, `text_layout`, `rich_text_layout` | `rich_text.rs:StyledText::new(`, `interactive_text.rs:InteractiveText::new(`, `text_layout.rs:.paint_foreground(` | `native_text_test.rb`, `native_shaped_test.rb`, `interactive_text_test.rb`, `native_inline_layout_test.rb` | Use overlapping font and highlight layers, rich tooltips and live UTF-8 layout queries. Keep immutable copies of measured lines and glyph runs. |
| `uniform_list` | direct | `uniform_list` | `lists.rs:uniform_list((`, `uniform.rs:.with_decoration(` | `native_uniform_test.rb`, `native_lazy_test.rb`, `native_decor_test.rb`, `native_uniform_overlays_test.rb` | Sample dimensions or fix them, flip display order, request scroll targets and stack interactive decoration layers above visible rows. |

Search by native name with `gpui elements`, then run `gpui examples native` to find small English demonstrations. Use `gpui example --inspect native/list` to inspect one without opening a window.

Queries can compose multiple children. Give each list row one root, such as a row or column.
You can nest `container_query`, `list`, `uniform_list` and `scroll` inside measured content.
For example, [native/layers](../examples/native_layers.rb) builds a list of marker positions
beside a measured canvas. Give every mounted scroll area its own handle and every visible
editor its own state. Removed rows stop receiving events. Avoid recursive builders; the
renderer rejects cycles and limits deferred viewport nesting to 128 ancestors.
Transient animation frames and list decorations cannot own scroll viewports.

## Beyond module names

The snapshot declares **56 public types** at module scope: 41 structs, 10 enums
and 5 traits. These are not 56 widgets or Ruby classes. The inventory includes
state and implementation types, even the doc-hidden `InteractiveTextState`.
The matrix above describes the Ruby operations, not a one-to-one type mapping.

- **anchored** — `AnchoredState`, `Anchored`, `AnchoredFitMode`, `AnchoredPositionMode`
- **animation** — `Animation`, `AnimationExt`, `AnimationElement`, `SpringAnimationElement`
- **canvas** — `Canvas`
- **container_query** — `ContainerQuery`
- **deferred** — `Deferred`
- **div** — `Div`, `DivFrameState`
- **image_cache** — `ImageCacheElement`
- **img** — `ImageStyle`, `StyledImage`, `Img`, `ImgLayoutState`
- **interactivity** — `DragMoveEvent`, `InteractiveElement`, `StatefulInteractiveElement`, `HoverListenerMode`, `DivInspectorState`, `Interactivity`, `InteractiveElementState`, `ElementClickedState`, `ElementHoverState`, `Stateful`, `ScrollAnchor`, `ScrollHandle`
- **list** — `List`, `ListState`, `FollowMode`, `ListAlignment`, `ListScrollEvent`, `ListSizingBehavior`, `ListMeasuringBehavior`, `ListHorizontalSizingBehavior`, `ListPrepaintState`, `ListOffset`
- **surface** — `SurfaceSource`, `Surface`
- **svg** — `Svg`
- **text** — `Text`, `StyledText`, `TextLayout`, `InteractiveText`, `InteractiveTextState`
- **uniform_list** — `UniformList`, `UniformListFrameState`, `UniformListScrollHandle`, `ScrollStrategy`, `DeferredScrollToItem`, `UniformListScrollState`, `ItemSize`, `UniformListDecoration`

The pinned crate has **13** top-level element modules. Its interaction traits
live in `div.rs`; the upstream snapshot splits out `interactivity.rs` and its
[private tooltip helper](https://github.com/zed-industries/gpui/blob/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements/interactivity/tooltip.rs).
The helper is not a fifteenth public module. Other declarations also move:
for example, the crate declares `ImageCacheProvider` in `image_cache.rs`,
but the snapshot's element file only declares `ImageCacheElement`.
This inventory does not count associated methods, macros, constructors,
constants or types outside the upstream element files.

## Reproduce the audit

From a source checkout with the development bundle installed:

```sh
bundle exec ruby script/audit_elements.rb
bundle exec ruby script/audit_elements.rb \
  --upstream /path/to/gpui/crates/gpui/src/elements \
  --crate /path/to/gpui-0.3.0/src/elements
```

The first command checks counts, references to public Ruby builders, parsed
RBS, Rust source fragments and test files. The optional paths also verify
module exports and exact Rust contents for each snapshot. `--upstream` checks
every listed type name against the declaring file. No network or OS window
is needed. These checks do not run the renderer, prove platform accessibility
or exercise every option. Run `bundle exec ruby script/check.rb` for the
separate headless suite. See [capabilities](coverage.md) for the wider API.
