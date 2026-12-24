#!/usr/bin/env bash
# Dependencies for the hosted Ubuntu 24.04 build and clean consumer jobs.
set -euo pipefail
case "${1:-}" in
  build)
    packages=(clang libclang-dev pkg-config libfontconfig1-dev libasound2-dev
      libx11-xcb-dev libxcb-xkb-dev libxkbcommon-x11-dev libwayland-dev libvulkan-dev
      libegl1-mesa-dev libxkbcommon-dev libx11-dev libssl-dev libzstd-dev)
    ;;
  runtime)
    packages=(libfontconfig1 libasound2t64 libx11-xcb1 libxcb-xkb1 libxkbcommon-x11-0
      libwayland-client0 libvulkan1 libegl1 libxkbcommon0 libx11-6 libzstd1)
    ;;
  *) echo 'usage: bash script/ci_linux.sh build|runtime' >&2; exit 2 ;;
esac

sudo apt-get update
sudo apt-get install -y --no-install-recommends "${packages[@]}"
