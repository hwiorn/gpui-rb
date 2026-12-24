# GPUI-25 to GPUI-28: application controls and example

Contract: `docs/requirements/application-controls.allium`

A scan of the public GPUI 0.3.0 App, Window and Context methods found 318 names the
bridge never mentions. Most are Rust internals, element authoring, or debugging.

| Task | Scope |
| --- | --- |
| GPUI-25 | Quit notice, keystrokes, environment and its changes, shared search text and selection, application controls |
| GPUI-26 | Borderless fullscreen, titlebar, traffic lights, background, edge resize, window menu |
| GPUI-28 | `native/services`: one screen that exercises every service |

Left out on purpose:

- `restart` ends the process through AppKit, which would skip Ruby's own shutdown.
- Screen capture needs a frame stream, a permission flow and a privacy design.
- Tab bookkeeping, inspector, debug overlay, touch and mobile functions are internal
  or have no desktop use. HTTP client and assets have Ruby equivalents.

The quit notice runs synchronously. Queued desktop commands may never run after it,
so an application must save with ordinary Ruby file calls.

## Dropped: GPUI-27

A `gpui bundle` command was written and then removed at the user's request. This
project provides a gem for building applications; packaging them is out of scope.
Links reach an application only from its own bundle, which its developer supplies.
