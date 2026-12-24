# Credits

## gpui-rb

Copyright (c) 2026 Tim Lee <hwiorn@gmail.com>. Original work is available
under the [MIT license](LICENSE). The upstream material below retains its
own terms.

## GPUI

Thank you to Zed Industries and the GPUI contributors. The binding uses
[gpui 0.3.0](https://docs.rs/crate/gpui/0.3.0) and includes a copy of the
[Apache License, Version 2.0](ext/gpui/LICENSE-APACHE).

- **Text input.** Copyright 2022 - 2025 Zed Industries, Inc.
  `ext/gpui/src/input.rs` adapts [the GPUI input example](https://docs.rs/crate/gpui/0.3.0/source/examples/input.rs).
  Changes include state synchronization, keyed lifetimes, local shortcuts
  and GPUI Plain styling.
- **Example programs.** The [47 Ruby adaptations](examples/CATALOG.md#gpui)
  are based on the [GPUI examples at 6aa42c9](https://github.com/zed-industries/gpui/tree/6aa42c98805f7eddafad72376316d0c75cbb0975/crates/gpui/examples).
  We rewrote the programs for the Ruby DSL, changed the copy, used
  deterministic inputs and substituted offline behavior where noted.
  The 41 media files in `examples/gpui/media/` are original local examples.
  [The catalog manifest](examples/catalog.json) records the source and media hashes.
- **Element reference.** The [operation guide](docs/element-methods.md)
  compares the [GPUI elements at 3a887c8](https://github.com/zed-industries/gpui/tree/3a887c8b1ecff68d0783a5383626f877ffda44fb/crates/gpui/src/elements)
  with the [pinned crate](docs/element-crate.md). This is a different
  snapshot from the example programs.

## Community inspiration

The [Awesome GPUI directory](https://zed-industries.github.io/awesome-gpui/)
([snapshot](https://github.com/zed-industries/awesome-gpui/tree/9795d9fcf7aca1bb4a30ee4f7e766eccbeba4491))
led us to four projects. These [small Ruby studies](examples/CATALOG.md#awesome-gpui)
recreate interactions, not the original apps. They do not bundle those
projects' code, branding or artwork.

- [Flowlist](https://github.com/Vulkan1125/flowlist/blob/61aa287bb7991f734acb966f9ce48c56432d715c/crates/flowlist/src/main.rs) — inbox and tag filtering.
- [FXCalc](https://github.com/El3ubid/fxcalc/blob/190ee149d24a1bfa4a4a7cf67904b4910b383272/crates/app/src/main.rs) — conversion board and keypad.
- [Markdown Viewer](https://github.com/bryaneaton13/markdown-viewer/blob/91f8ddc36f89d164fc8d79a5e9d449d2968362eb/crates/app/src/main.rs) — split preview and search.
- [Tallypad](https://github.com/aimen08/tallypad/blob/570a998aab5056aba66a129daa7c8b38ad266bfa/src/main.rs) — named calculations in a notepad.

## Native dependencies

The binary gem includes the platform-specific `THIRD_PARTY_NOTICES.json`.
See [how the notices are collected](docs/notices.md) and the
[release archives and source checks](docs/native-sources.md). This page
does not replace the license and notice texts.

[Pathfinder geometry 0.5.1](https://docs.rs/crate/pathfinder_geometry/0.5.1/source/src/)
includes these notices in its published Rust sources:

> Copyright © 2019 The Pathfinder Project Developers.
>
> Copyright © 2020 The Pathfinder Project Developers.

**Attribution still to verify.** The following releases declare licenses,
but the reviewed sources do not establish individual copyright statements.
A generic SPDX license text or package author is not a substitute. The
links identify the packages, not presumed copyright holders.

- [objc2 family](https://github.com/madsmtm/objc2/blob/7b1abfd750a2cacaea71d6a56ecfb83cb7de560b/LICENSE.md)
  (including the upstream note about Apple SDK material):
  [block2 0.6.2](https://crates.io/crates/block2/0.6.2),
  [dispatch2 0.3.1](https://crates.io/crates/dispatch2/0.3.1),
  [objc2 0.6.5](https://crates.io/crates/objc2/0.6.5),
  [objc2-app-kit 0.3.2](https://crates.io/crates/objc2-app-kit/0.3.2),
  [objc2-core-foundation 0.3.2](https://crates.io/crates/objc2-core-foundation/0.3.2),
  [objc2-core-graphics 0.3.2](https://crates.io/crates/objc2-core-graphics/0.3.2),
  [objc2-core-text 0.3.2](https://crates.io/crates/objc2-core-text/0.3.2),
  [objc2-core-video 0.3.2](https://crates.io/crates/objc2-core-video/0.3.2),
  [objc2-encode 4.1.0](https://crates.io/crates/objc2-encode/4.1.0),
  [objc2-foundation 0.3.2](https://crates.io/crates/objc2-foundation/0.3.2),
  [objc2-metal 0.3.2](https://crates.io/crates/objc2-metal/0.3.2),
  [objc2-quartz-core 0.3.2](https://crates.io/crates/objc2-quartz-core/0.3.2),
  [objc2-security 0.3.2](https://crates.io/crates/objc2-security/0.3.2),
  [objc2-uniform-type-identifiers 0.3.2](https://crates.io/crates/objc2-uniform-type-identifiers/0.3.2),
  [objc2-user-notifications 0.3.2](https://crates.io/crates/objc2-user-notifications/0.3.2).
- [SeaHash](https://gitlab.redox-os.org/redox-os/seahash/-/tree/94b632aeac099031c373599313d5b5f0acbbaec0):
  [seahash 4.1.0](https://crates.io/crates/seahash/4.1.0).
