# GPUI-17: document window services

Contract: `docs/requirements/document-window.allium`

A document application could not refuse a close, show unsaved changes or learn
that its window became active. GPUI 0.3 offers all of these.

| Clause | Task |
| --- | --- |
| CloseRequest, CloseCommand | `on_close_request:` window option, `dispatch_close_request`, native close handler |
| WindowActivation | `on_activate:` window option, `dispatch_activation`, activation observer |
| DocumentState | `desktop.edited=`, `desktop.document_path=` |
| DocumentServices | `desktop.open_path`, `add_recent_document`, `request_attention`, `bell` |

An accepted close is queued behind the work its callback requested. The platform
first receives `false`, and the next tick runs openings, updates, commands and then
the close. Answering `true` directly would drop that work with the window.

Handlers are installed only when the option is given, like `on_resize:`.
A failed close callback answers false; the window group then closes every window
and re-raises the original exception.

Not included: credentials, dock menus, clipboard images, URL schemes, window
tabs and power events.
