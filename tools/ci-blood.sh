#!/usr/bin/env bash
# Bootstrap a clean CI checkout without a package manager or a global install.
set -euo pipefail
prefix=${1:?usage: bash tools/ci-blood.sh NEW_INSTALL_DIR}
version=$(sed -nE 's/^ *toolchain: "([0-9.]+)".*/\1/p' workspace.blood)
case "$version-$(uname -s)-$(uname -m)" in
  0.0.26-Darwin-arm64)
    host=macos-arm64
    sha=d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028 ;;
  0.0.26-Linux-x86_64)
    host=linux-x86_64
    sha=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
  *) echo "Missing CI pins for Blood $version on $(uname -sm)" >&2; exit 1 ;;
esac
# v0.0.26, the same package selection as the development flake.
source=5e39bf1df33b6f948a10ad29dc8060682bf0233d
sdk_sha=36fb208d58bd6f8c749ca3d540fd16a3fa39a9d50f78456350c7fe72bf13f6ac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fetch() {
  curl --fail --silent --show-error --location --retry 3 "$1" -o "$work/$2"
  (cd "$work" && printf '%s  %s\n' "$3" "$2" | shasum -a 256 -c -)
}
mkdir "$prefix" pkg
fetch "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$host.tar.gz" blood.tar.gz "$sha"
fetch "https://codeload.github.com/anomalyco/blood/tar.gz/$source" sdk.tar.gz "$sdk_sha"
tar -xzf "$work/blood.tar.gz" -C "$prefix" blood std-store share LICENSE
# ui.app's own tests require a standalone workspace with WindowHost.
tar -xzf "$work/sdk.tar.gz" -C pkg --strip-components=2 --exclude='*/pkg/ui/app/*_tests.blood' \
  "blood-$source/pkg/"{abi,color,gpu,motion,verify,ui}
