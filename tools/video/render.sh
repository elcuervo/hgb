#!/usr/bin/env bash
# Apple Silicon, Xcode command line tools, Ruby and FFmpeg.
# From the repository root: nix shell nixpkgs#ffmpeg-headless -c bash tools/video/render.sh
set -euo pipefail

cd "$(dirname "$0")/../.."
out="$PWD/build/film"
mkdir -p "$out"
work=$(mktemp -d "$PWD/build/film-tools.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
ruby tools/video/hgb.rb > "$work/hgb.json"

# The v0.1.1 CLI delegates Metal renders to scripts/bloodshot in its working
# directory. Use the matching release's host and its own pinned Blood compiler.
cd "$work"
fetch() {
  local archive=$1 digest=$2
  curl -fsSL "https://github.com/anomalyco/bloodshot/releases/download/v0.1.1/$archive" -o "$archive"
  printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
  tar -xzf "$archive"
}
fetch bloodshot-0.1.1-macos-arm64.tar.gz e75da3d380bf8b440f13800d7ad7148d3d218822aa512d0309d42650c94c9486
fetch bloodshot-source-0.1.1.tar.gz 07a71dce12b05cf6eaecdfd7b53761c0291294b045ffbea80108f553305e95ff
cd bloodshot-0.1.1
./scripts/bloodshot setup
../bloodshot project validate "$work/hgb.json" --preflight
../bloodshot project still "$work/hgb.json" --at f530 -o "$work/poster.png"
../bloodshot project render "$work/hgb.json" --engine metal --codec h264 -o "$work/hgb.mp4"
mv "$work/hgb.json" "$work/poster.png" "$work/hgb.mp4" "$out/"
