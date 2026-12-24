# Native source evidence

The original 17 SPDX fallbacks are enumerated in
the checkout under `script/licenses/attribution.json`. Each entry records
the published archive SHA-256, Git revision from the release, manifest path,
manifest SHA-256 and verification scope. `script/licenses/sources.json`
records repository, declared expression and content-addressed text sources.
All 17 published archives matched Cargo.lock. None supplied standalone grant
files. The grant in the report remains a **separately labelled SPDX fallback**,
not evidence of an identified copyright holder.

## Findings

* **15 objc2-family releases, five Git snapshots.** Each package's original
  manifest matches its Git file byte for byte. All five root LICENSE.md files
  match the same [upstream notice](https://raw.githubusercontent.com/madsmtm/objc2/7b1abfd750a2cacaea71d6a56ecfb83cb7de560b/LICENSE.md)
  retained verbatim. It describes the four MIT-only packages, the other
  alternatives, and upstream uncertainty about Apple SDK-derived material.
  It does not supply individual copyright statements. References such as
  NSMetadataItemCopyrightKey in generated bindings are **not** such statements.
  Keep all 15 attribution warnings and the SDK discussion.
* **seahash 4.1.0.** The GitLab manifest matches the exact release manifest.
  Both say MIT. Neither the inspected repository snapshot nor the release
  contains a standalone license/notice or a copyright statement to credit.
  Retain a warning; package author metadata is not a substitute.
* **pathfinder_geometry 0.5.1.** The released source includes the 2019 and
  2020 notices of The Pathfinder Project Developers. Both distinct lines are
  copied verbatim from Rust file headers, including src/lib.rs and src/angle.rs,
  into NOTICE-upstream. The declared MIT/Apache-2.0 choice is also stated in
  source headers. The recorded commit was unavailable (GitHub archive 404,
  commit API 422). At a **different revision**, the original manifest and
  all nine Rust files match the [published source tree](https://github.com/servo/pathfinder/tree/1cd5966d3d7c3d395b6886d1ed63eb7b306f9be3/geometry)
  byte for byte, with no extra or missing files. This confirms content,
  not the unavailable commit's identity. No repository-root attribution
  was substituted for the release's own headers.

## Offline reproduction

Run from the checkout, using one trusted directory containing the indicated
files, without network access, a Rust build or an installed native extension:

    ruby script/attribution.rb DIRECTORY
    ruby script/attribution.rb --git DIRECTORY

The first command accepts an existing Cargo registry cache directory containing
all 17 .crate files. It checks archive hashes before reading members, original
manifest hashes, clean VCS revisions, license-like filenames and distinct Rust
copyright header lines. The second additionally compares manifests and root
license/notice files for the five objc2 revisions and seahash, plus the
complete Pathfinder `geometry/` tree, in the seven Git archives below named
COMMIT.tar.gz. Pathfinder is marked crate-only for its recorded revision;
its separate identical-source match is printed after the recorded revision. The Git comparison checks
document bytes, not the authorship or signature of the Git commits. Use trusted
upstream archives. Neither command installs anything or executes archive code.

## Exact release sources

* [block2 0.6.2](https://static.crates.io/crates/block2/block2-0.6.2.crate) — `b4167b582b2f75f9a1be75495c41b765344fd03c` (git-manifest)
* [dispatch2 0.3.1](https://static.crates.io/crates/dispatch2/dispatch2-0.3.1.crate) — `8852b424193ca41602281b3d7540d7c8ed51e49a` (git-manifest)
* [objc2 0.6.5](https://static.crates.io/crates/objc2/objc2-0.6.5.crate) — `d7d2fa23ceaa5e6096c923b081040e5d81b3b9df` (git-manifest)
* [objc2-app-kit 0.3.2](https://static.crates.io/crates/objc2-app-kit/objc2-app-kit-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-core-foundation 0.3.2](https://static.crates.io/crates/objc2-core-foundation/objc2-core-foundation-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-core-graphics 0.3.2](https://static.crates.io/crates/objc2-core-graphics/objc2-core-graphics-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-core-text 0.3.2](https://static.crates.io/crates/objc2-core-text/objc2-core-text-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-core-video 0.3.2](https://static.crates.io/crates/objc2-core-video/objc2-core-video-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-encode 4.1.0](https://static.crates.io/crates/objc2-encode/objc2-encode-4.1.0.crate) — `8d214f5477365ffcbcbb7de058c86ed9a518efb7` (git-manifest)
* [objc2-foundation 0.3.2](https://static.crates.io/crates/objc2-foundation/objc2-foundation-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-metal 0.3.2](https://static.crates.io/crates/objc2-metal/objc2-metal-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-quartz-core 0.3.2](https://static.crates.io/crates/objc2-quartz-core/objc2-quartz-core-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-security 0.3.2](https://static.crates.io/crates/objc2-security/objc2-security-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-uniform-type-identifiers 0.3.2](https://static.crates.io/crates/objc2-uniform-type-identifiers/objc2-uniform-type-identifiers-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [objc2-user-notifications 0.3.2](https://static.crates.io/crates/objc2-user-notifications/objc2-user-notifications-0.3.2.crate) — `7b1abfd750a2cacaea71d6a56ecfb83cb7de560b` (git-manifest)
* [pathfinder_geometry 0.5.1](https://static.crates.io/crates/pathfinder_geometry/pathfinder_geometry-0.5.1.crate) — `a5e98fac00f433fe2ff4b2135383d82491b8bfc5` (crate-only)
* [seahash 4.1.0](https://static.crates.io/crates/seahash/seahash-4.1.0.crate) — `94b632aeac099031c373599313d5b5f0acbbaec0` (git-manifest)

## Git snapshots actually compared

* [7b1abfd750a2cacaea71d6a56ecfb83cb7de560b.tar.gz](https://codeload.github.com/madsmtm/objc2/tar.gz/7b1abfd750a2cacaea71d6a56ecfb83cb7de560b)
* [8852b424193ca41602281b3d7540d7c8ed51e49a.tar.gz](https://codeload.github.com/madsmtm/objc2/tar.gz/8852b424193ca41602281b3d7540d7c8ed51e49a)
* [8d214f5477365ffcbcbb7de058c86ed9a518efb7.tar.gz](https://codeload.github.com/madsmtm/objc2/tar.gz/8d214f5477365ffcbcbb7de058c86ed9a518efb7)
* [b4167b582b2f75f9a1be75495c41b765344fd03c.tar.gz](https://codeload.github.com/madsmtm/objc2/tar.gz/b4167b582b2f75f9a1be75495c41b765344fd03c)
* [d7d2fa23ceaa5e6096c923b081040e5d81b3b9df.tar.gz](https://codeload.github.com/madsmtm/objc2/tar.gz/d7d2fa23ceaa5e6096c923b081040e5d81b3b9df)
* [94b632aeac099031c373599313d5b5f0acbbaec0.tar.gz](https://gitlab.redox-os.org/redox-os/seahash/-/archive/94b632aeac099031c373599313d5b5f0acbbaec0/seahash-94b632aeac099031c373599313d5b5f0acbbaec0.tar.gz)
* [1cd5966d3d7c3d395b6886d1ed63eb7b306f9be3.tar.gz](https://codeload.github.com/servo/pathfinder/tar.gz/1cd5966d3d7c3d395b6886d1ed63eb7b306f9be3) — Pathfinder content comparison only.
