# GPUI-29 and GPUI-30: input, visibility and platform information

Contract: [input-and-platform.allium](../requirements/input-and-platform.allium)

The goal is to expose more of GPUI 0.3.0 to Ruby applications. Publishing the
gem or the repository is not part of this work.

## GPUI-29: window and input

1. `on_visibility:` reports when a window is covered or visible again.
2. `on_key_intercept:` sees a key before fields and commands; `true` consumes it.
3. `desktop.input_state`, `cancel_drag`, `start_move` and `input_region=`.

## GPUI-30: platform and text

1. `desktop.platform` and `text_rendering=`.
2. `on_missing_text:`. GPUI keeps one such callback per application, so the
   window group registers it once and tells every window that asked.
3. `store_credential(..., replace: false)`, `desktop.tabs` and `tab_group=`.

## Order for each part

Failing Ruby tests, Ruby code, failing in-memory platform test, bridge code,
signatures, documentation, all checks, independent review.

## Not bound

- Rem size: Ruby styles use logical pixels, so it would change little.
- Application path: it exists only inside an application bundle on macOS.
- Mobile, profiler and Rust action APIs.
