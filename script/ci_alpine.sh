#!/bin/sh
# Check the project inside a ruby:*-alpine container whose working directory is the checkout.
set -eu
apk add --no-cache build-base clang-dev llvm-dev pkgconf cmake curl git bash ffmpeg ttf-dejavu \
  fontconfig-dev alsa-lib-dev libx11-dev libxcb-dev libxkbcommon-dev wayland-dev vulkan-loader-dev \
  mesa-dev openssl-dev zstd-dev linux-headers yaml-dev libffi-dev
# The extension holds the accessibility names ".../accessible/root" and "/org/a11y/..." side by side,
# which reads like a private file in /root. Build with a home that cannot be mistaken.
export HOME=/var/lib/gpui-build
export RUSTUP_INIT_SKIP_SUDO_CHECK=yes
mkdir -p "$HOME"
command -v cargo >/dev/null 2>&1 || {
  curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal -c rustfmt
  PATH="$HOME/.cargo/bin:$PATH"
}
# Rust links musl statically by default, which can neither load libclang nor produce a Ruby extension.
export PATH LANG=C.UTF-8 RUSTFLAGS="-C target-feature=-crt-static"
bundle install
bundle exec ruby script/check.rb
# The packaged build also checks that the file is a musl library.
ruby script/native.rb check-host "$PLATFORM" 4.0
ruby script/native.rb compile
