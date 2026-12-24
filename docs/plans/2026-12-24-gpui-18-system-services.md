# GPUI-18 to GPUI-24: remaining application services

Contract: `docs/requirements/system-services.allium`, extended by each task.

| Order | Task | Scope |
| --- | --- | --- |
| 1 | GPUI-18 | Clipboard images and copied files |
| 2 | GPUI-19 | Idle sleep prevention, sleep and wake, power mode, thermal state |
| 3 | GPUI-20 | Opened URLs, URL scheme registration, reopen |
| 4 | GPUI-21 | Dock menu |
| 5 | GPUI-22 | Credentials |
| 6 | GPUI-23 | Appearance, displays, scale, file preview, character palette |
| 7 | GPUI-24 | Native window tabs |

Each task starts with failing tests, uses the existing desktop request and reply
queue where it can, and never opens a window or touches the real clipboard or
keychain in tests.

## GPUI-18

`copy_image`, `paste_image` and `paste_paths` stay separate from the text-only
`paste`, whose behaviour does not change. Clipboard contents come from other
programs, so an image that cannot be displayed is reported as nil, not an error.

## GPUI-19

The view owns the granted guard itself. A guard inside a canceled task would be
dropped only on the executor's next turn, which never comes when the last window
closes and the event loop stops while the Ruby process keeps running.
A second `prevent_sleep` replaces the first. GPUI has no public observer for power
mode changes, so the mode can only be queried.

## GPUI-20

macOS reports launch URLs before the run callback, so a native inbox keeps them
until the application context exists, and Ruby keeps them until a window that
handles URLs opens, even one declared later. At most 256 are kept. URLs come from other programs and reach Ruby as plain frozen
strings. The Linux and Windows backends of GPUI 0.3.0 store the URL and reopen
callbacks but never call them, so both work on macOS only.

## GPUI-21

`Commands#dock_menu` reuses the menu builder and the registered commands. The dock
menu is normally used while the application is inactive. GPUI then has no active
window and dispatches only to global listeners, so one listener forwards the
command to the front window. GPUI 0.3.0 ignores dock menus on Linux.

## GPUI-22

A failed keychain call is an expected answer, such as a denied prompt, so it is
passed to the block instead of being raised. A result block is always required.
Tests never touch a real keychain; GPUI's test platform accepts writes and always
reads nothing.

## GPUI-23

`on_appearance` reports once when the window opens, like `on_resize`. Displays use
the same order as `WindowFeatures#display`, so an index from one works in the other.

## GPUI-24

Tabs are a macOS feature. AppKit's automatic tabbing switch is global and GPUI sets
it for every window it opens, so all windows of a group need the same `tab_group`.
