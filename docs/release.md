# Building GPUI gems

## Local development: one Ruby, one host

Use the current CRuby with Bundler, Rust stable, libclang and the platform
SDKs. Run `bundle install`, then `bundle exec ruby script/check.rb`. This
exercises the production schema and GPUI's in-memory test platform, not OS
windows. It does not switch Rubies, build a release matrix or publish a gem.

To try a local source and single-ABI package on this machine:

```sh
mkdir -p pkg
cargo fetch --locked --manifest-path ext/gpui/Cargo.toml
platform=$(ruby -r ./script/native -e 'print Native.platform')
abi=$(ruby -e 'print RUBY_VERSION.split(".").first(2).join(".")')
name=$(ruby -r ./script/native -e 'print Native.spec.full_name')
gem build gpui.gemspec --output "pkg/$name.gem"
ruby script/native.rb compile
ruby script/native.rb package "$platform" "$abi"
ruby script/verify_native.rb "pkg/$name-$platform.gem"
```

A single-ABI gem is only for local testing. Never upload it as a platform
release: the combined package has the same filename and cannot replace an
already published file.

## GitHub Actions

Neither workflow has run on GitHub yet. The steps below describe what they are
written to do; the only local evidence is Apple Silicon macOS with Ruby 4.0.
Treat the first run as a trial, not as a routine release.

- [CI](../.github/workflows/ci.yml) runs on pull requests and pushes to
  `main`: Ubuntu with Ruby 3.2, 3.4 and 4.0, plus Apple Silicon macOS with
  4.0. It validates RBS, runs the headless suite (including video tests with
  FFmpeg) and builds the source gem. No release artifacts are uploaded.
- [Native candidates](../.github/workflows/native.yml) runs only on manual
  dispatch or a `v*` tag. A tag must equal `v` plus the gemspec version.
  After the same CI gate, each target compiles once per supported Ruby minor.
  The platform packager checks that all ABI inputs have the same source
  digest and [dependency notices](notices.md), and includes
  `THIRD_PARTY_NOTICES.json` in the gem.
- Each host verifies checksums and installs its combined platform gem on
  every ABI. A separate job builds, installs and exercises the Ruby-platform
  source fallback. The final `verified-gems` artifact contains exactly six
  platform gems, one source gem and `SHA256SUMS`. Intermediate `abi-*` and
  `gem-*` artifacts are for job handoff, not distribution.

Both workflows use read-only repository permissions. They do not create
GitHub Releases or push to RubyGems. Before a separate owner-authorized
publication, verify the downloaded checksums, review all provenance flags
and [credits](../CREDITS.md), and inspect dynamic linkage. Keep credentials
outside the repository.

Three items must be settled before the first publication. The final assembly
step has no automated test of its success path or of a platform gem that lacks
an ABI. Actions, the Rust
toolchain and the gems installed by the verification jobs are not pinned to
exact revisions. The minimum glibc and macOS versions are not measured either:
the build hosts are Ubuntu 24.04 (glibc 2.39) and macOS 15, so older systems
may fail to load the extension.

To finish an interrupted publication, run the workflow with `publish_tag` from
that tag, not from `main`: each version knows its own set of platforms. This
works from v0.0.1.pre.2 on. For example `gh workflow run native.yml --ref v0.0.1.pre.3 -f publish_tag=v0.0.1.pre.3`.

## Candidate checks (not a release)

The release matrix targets CRuby 3.2, 3.3, 3.4, 4.0 and 4.1 on Apple Silicon,
Intel macOS, GNU Linux (x86_64 and aarch64; Ubuntu 24.04) and Windows with
UCRT (x64; ARM64 from CRuby 3.4, its first official build). This is
a build plan, not a compatibility claim. GNU Linux requires the matching
glibc baseline and graphics, font, X11 and Wayland runtime libraries; see
[the runner setup](../script/ci_linux.sh) for Ubuntu packages. The packager also knows
Alpine Linux (x86_64 and aarch64, musl). The platforms workflow builds and
checks Alpine on both architectures, which is not a release candidate, and
Windows on every change of `main`. Building the source gem on Alpine needs
`RUSTFLAGS="-C target-feature=-crt-static"`. On Linux, do not build or verify
packages with `HOME=/root`: accessibility names inside the extension look like
a path there, so set `HOME` to another directory first. Do not advertise a platform from
header checks. The Ruby-platform gem requires Cargo and platform build tools;
use Bundler's force_ruby_platform option to explicitly build from source.

Install json, rexml (~> 3.4), Bundler and Steep (~> 1.10) before verification.
Use a recent RubyGems that preserves the -gnu platform suffix. Run
`ruby script/verify_native.rb FILE.gem --full` for each host and Ruby minor.
The verifier requires the complete ABI set, checks bounds, contents,
architecture and duplicate artifacts, loads the host extension, validates
a frame without a GUI, then runs test/installed.rb (consumer CLI,
Steep and language server). Omitting --full allows a contiguous subset
for local development only. File headers cannot establish Ruby ABI
compatibility. A successful install and test on one Ruby does not establish
compatibility on the others. Never publish candidates that failed a job.
