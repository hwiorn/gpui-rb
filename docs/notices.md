# Native dependency notices

See [Credits](../CREDITS.md) for upstream projects, adaptations and attribution status.

Use a trusted, populated local Cargo cache on each build host. From the
checkout, run `ruby script/notices.rb` and capture stdout separately from
stderr in a private staging directory outside the source tree. No network,
build or installation step is performed. This is a host report, not a
cross-compilation report.

The JSON contains the Rust host triple, Cargo.lock SHA-256, and sorted,
deduplicated packages with versions, declared license expressions and
verbatim UTF-8 file text. The dependency set is Cargo's locked, offline
host tree (normal and build edges, including procedural macros). It is
deliberately conservative, not a reconstruction of the final linker map.
Only crates.io cache entries and regular, nonempty, top-level license,
copying, copyright and notice files up to 1 MiB are supported. Unexpected
sources and unsafe paths fail rather than falling back to a broad scan.

- Exit 0: every selected dependency supplied a candidate license file.
- Exit 2: the report lists unresolved package names and versions in
  `missing`. An SPDX expression or copyright notice alone is insufficient.
- Other nonzero: collection failed. Do not reuse a partial or older report.

Before packaging, require a successful report matching the target and
lock digest, and compare its SHA-256 across Ruby ABI artifacts for that
host. Stage one identical copy as THIRD_PARTY_NOTICES.json in the binary
gem and verify its bytes after installation. Do not ship unresolved
reports. Review missing texts against the precise upstream release before
changing the gate. Separately inspect bundled fonts, nested third-party
code, platform libraries, runtime artifacts, notices and license terms.
Successful collection alone is not legal clearance or release approval.

## Pinned fallback texts

Populate the cache in a separate provisioning step using
`cargo fetch --locked --manifest-path ext/gpui/Cargo.toml`. Target-only
fetches may omit host dependencies needed by Cargo. Collection itself
always runs offline. To audit a specific resolved target without compiling:

    ruby -r ./script/notices -e 'puts JSON.pretty_generate(NativeNotices.for_target(ARGV.fetch(0)))' x86_64-unknown-linux-gnu

For crates that omit the file, script/licenses/sources.json indexes exact
crate versions, Cargo repository URLs, declarations, .cargo_vcs_info.json
commits, source paths and SHA-256 text blobs. GitHub license files can be
rechecked at https://raw.githubusercontent.com/OWNER/REPO/COMMIT/PATH.
A changed release or manifest does not silently inherit a previous text.

For releases that explicitly declare MIT but supply no full grant, the
collector separately labels the grant and disclaimer from SPDX MIT at
commit 8ef412df51e71cd92dafdf837676973375627222. The unfilled template
copyright line is not an upstream attribution and is excluded. The
objc2 SDK licensing discussion is retained as an upstream notice where
applicable. The grant is not evidence of a verified copyright holder.
Check all NOTICE-provenance review flags before distribution; do not
treat zero missing texts as an attribution or legal approval.

## Verify the 17 reviewed fallbacks

See [Native source evidence](native-sources.md) for audit scope and limitations.
The provenance records distinguish confirmed release archives from comparisons
with Git snapshots. They retain an attribution warning when no copyright
statement was located. Cargo authors, repository owners and SPDX placeholders
are not substituted for such statements. Run the offline audit before staging
the report; a successful host report alone does not re-download or authenticate
a Cargo cache.
