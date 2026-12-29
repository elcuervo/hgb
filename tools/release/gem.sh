#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 3 ]]; then
    echo 'usage: bash tools/release/gem.sh HOST ARCHIVE OUTPUT_DIRECTORY' >&2
    exit 1
fi
host=$1
archive=$2
output=$(cd -- "$3" && pwd)
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
case $host in
    macos-arm64) platform=arm64-darwin ;;
    linux-arm64) platform=aarch64-linux ;;
    linux-x86_64) platform=x86_64-linux ;;
    *) echo "unsupported release host: $host" >&2; exit 1 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/hgb-gem.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/package"
tar -xzf "$archive" -C "$work/package"
mkdir -p "$work/package/libexec"
mv "$work/package/hgb" "$work/package/libexec/hgb"
cp "$repo/hgb.gemspec" "$repo/package.blood" "$work/package/"
mkdir -p "$work/package/exe"
cp "$repo/exe/hgb" "$repo/exe/hirb" "$work/package/exe/"
chmod 755 "$work/package/exe/hgb" "$work/package/exe/hirb"
(
    cd "$work/package"
    HGB_GEM_PLATFORM=$platform gem build hgb.gemspec --output "$output/hgb-${platform}.gem"
)
