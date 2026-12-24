# Additional element declarations in gpui 0.3.0

These 34 names occur in the pinned crate’s element files, but not in the same inventory in [upstream 3a887c8](element-methods.md). This is a source location comparison, not a list of removed features. The same names can exist elsewhere in GPUI.

- **Ruby (29)**: a public operation or keyword.
- **Scoped (0)**: reserved for operations with only a partial Ruby counterpart.
- **Managed (4)**: GPUI owns the cache or object lifetime.
- **Hidden (1)**: only present with GPUI test support.

Inspect a case with `gpui elements with_scale_easing` or `gpui example --inspect native/cache`.

## [`image_cache`](https://docs.rs/crate/gpui/0.3.0/source/src/elements/image_cache.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| free | Ruby | `retain_all` | `ui.image_cache(:name)` retains entries across redraws by default; add `capacity:` for bounded eviction. [RBS](../sig/image_cache.rbs) |
| `ImageCache` | Managed | `load` | Load the local image through `store.load(path)` or a keyed subtree. GPUI resolves the cache instance; Ruby does not own the engine’s type-erased trait object. [RBS](../sig/image_store.rbs) [RBS](../sig/image_cache.rbs) |
| `AnyImageCache` | Managed | `load` | Load the local image through `store.load(path)` or a keyed subtree. GPUI resolves the cache instance; Ruby does not own the engine’s type-erased trait object. [RBS](../sig/image_store.rbs) [RBS](../sig/image_cache.rbs) |
| `ImageCacheItem` | Managed | `new` | `GPUI::ImageStore#load` returns the typed entry. The native cache creates and owns the in-flight image. [RBS](../sig/image_store.rbs) |
| `ImageCacheItem` | Ruby | `get`, `use_image` | `item.get` reads the latest state; `item.use_image` also subscribes. A ready entry exposes owned first-frame BGRA `pixels` for `ui.cached_image`, including after eviction. Animated images play through the original source. [RBS](../sig/image_store.rbs) [RBS](../sig/image_provider.rbs) |
| `ImageCacheProvider` | Managed | `provide` | `ui.image_cache(key, store:)` installs the native provider for the subtree. Create the store once outside the render block. [RBS](../sig/image_cache.rbs) [RBS](../sig/image_store.rbs) |
| `RetainAllImageCache` | Ruby | `new`, `clear`, `remove`, `len`, `is_empty` | `GPUI::ImageStore.new` exposes `clear`, `remove`, `length` and `empty?`. Counts reflect the last native snapshot, not pending requests. [RBS](../sig/image_store.rbs) |
| `RetainAllImageCache` | Ruby | `load` | `store.load(path)` and `provider.load(:name)` return an `ImageCacheItem`. Read `entry.pixels` on a ready entry; the owned BGRA snapshot remains valid independently of the cache. [RBS](../sig/image_store.rbs) [RBS](../sig/image_provider.rbs) |

## [`img`](https://docs.rs/crate/gpui/0.3.0/source/src/elements/img.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| `ImageSource` | Hidden | `is_asset_cached` | GPUI compiles this query only with test support. The in-memory test exercises it; it is not part of the production Ruby API. |
| `ImageSource` | Ruby | `remove_asset` | Use `store.remove_asset(path)` to evict the GPUI app asset. `provider.remove(name)` or `store.remove(key)` removes just that provider’s entry. Neither operation invalidates a previously copied pixel buffer. [RBS](../sig/image_store.rbs) [RBS](../sig/image_provider.rbs) |

## [`svg`](https://docs.rs/crate/gpui/0.3.0/source/src/elements/svg.rs)

| Owner | Route | Declared names | Ruby equivalent or boundary |
| --- | --- | --- | --- |
| `Transformation` | Ruby | `alpha`, `rotate`, `scale`, `translate`, `with_alpha`, `with_rotation`, `with_scaling`, `with_translation` | Use `alpha:`, `rotation:` in degrees, `scale:` and `translate:` directly on `ui.svg` or `ui.svg_data`. The builder combines the requested channels. [RBS](../sig/svg.rbs) |
| `TimedTransformation` | Ruby | `alternate`, `from`, `new`, `rotation`, `to`, `with_max_fps` | Pass `duration_ms:`, `from:`, the target channels or `spin:`, `alternate:` and `max_fps:` to `ui.svg` or `ui.svg_data`. [RBS](../sig/svg.rbs) |
| `TimedTransformation` | Ruby | `with_alpha_easing`, `with_easing`, `with_rotation_easing`, `with_scale_easing`, `with_translation_easing` | Supply a native preset or a live `->(t) { t * t }` to `easing:` or override `alpha_easing:`, `rotation_easing:`, `scale_easing:` and `translation_easing:` independently. Each callback receives normalized progress. [RBS](../sig/svg.rbs) |
