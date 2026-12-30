#!/usr/bin/env bash
# Bootstrap a clean CI checkout without a package manager or a global install.
set -euo pipefail
prefix=${1:?usage: bash tools/ci-blood.sh NEW_INSTALL_DIR}
version=$(sed -nE 's/^ *toolchain: "([0-9.]+)".*/\1/p' workspace.blood)
case "$version-$(uname -s)-$(uname -m)" in
  0.0.28-Darwin-arm64)
    host=macos-arm64
    sha=67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1 ;;
  0.0.28-Linux-x86_64)
    host=linux-x86_64
    sha=6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b ;;
  *) echo "Missing CI pins for Blood $version on $(uname -sm)" >&2; exit 1 ;;
esac
# v0.0.28, the same package selection as the development flake.
source=c3b7430d145ebedb7248e0b92a86780d14c8c211
sdk_sha=b5b87eea7f4be87bf54194b66977b2acbd07c45679f7fc3d77572fec9adc9804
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
