#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
repo=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/hgb-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

# Fetch the same fixed-output inputs as development, but never package a
# Nix-linked executable. Build with the system linker in a clean workspace.
nix build .#release-inputs --out-link "$work/inputs"
archive="hgb-$(cat "$work/inputs/host").tar.gz"
export PATH=/usr/bin:/bin
export COPYFILE_DISABLE=1
mkdir -p "$work"/{workspace,dist,home,hgb/bin,hgb/libexec/blood}
cp -R package.blood workspace.blood src viewer "$work/workspace/"
cp -R "$work/inputs/pkg/." "$work/workspace/pkg"
chmod -R u+w "$work/workspace/pkg"
tar -xzf "$work/inputs/blood.tar.gz" -C "$work/hgb/libexec/blood" blood std-store share LICENSE
(
    cd "$work/workspace"
    env -i PATH="$PATH" HOME="$work/home" BLOOD_CPU=generic \
        "$work/hgb/libexec/blood/blood" build hgb.main --release -o "$work/hgb/libexec/hgb"
)
install -m 755 tools/release/hgb.sh "$work/hgb/bin/hgb"
ln -s hgb "$work/hgb/bin/hirb"
cp -R LICENSE host src "$work/hgb/"
(
    cd "$work/dist"
    tar -czf "$archive" -C "$work" hgb
    shasum -a 256 "$archive" > "$archive.sha256"
)

# Exercise the exact installer, without a checkout, global Blood or Nix on PATH.
cd "$work"
env -i PATH="$PATH" HOME="$work/home" sh "$repo/site/install.sh" "$work/dist"
env -i PATH="$work/home/.hgb/bin:$PATH" HOME="$work/home" HGB_CACHE=0 \
    hgb "$repo/examples/fib.rb" -o "$work/fib"
diff -u <(printf '0\n1\n55\n6765\n') <(./fib)
printf 'n = 21\nn * 2\n' | env -i PATH="$work/home/.hgb/bin:$PATH" HOME="$work/home" hirb > hirb.out
diff -u <(printf '=> 21\n=> 42\n') hirb.out
mkdir -p "$repo/build/release"
cp dist/* "$repo/build/release/"
echo "Built and tested build/release/$archive"
