#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ ${GITHUB_REF_TYPE:-} == tag && ${GITHUB_REF_NAME:-} == v* ]]; then
    export HGB_GEM_VERSION=${GITHUB_REF_NAME#v}
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/hgb-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

# Fetch the same fixed-output inputs as development, but never package a
# Nix-linked executable. Build with the system linker in a clean workspace.
nix build .#release-inputs --out-link "$work/inputs"
host=$(< "$work/inputs/host")
if [[ $host != "${RELEASE_HOST:-$host}" ]]; then
    echo "Expected $RELEASE_HOST release platform, got $host" >&2
    exit 1
fi
archive="hgb-$host.tar.gz"
export PATH=/usr/bin:/bin
export COPYFILE_DISABLE=1
mkdir -p "$work"/{workspace,dist,home,hgb/bin,hgb/libexec/blood}
cp -R package.blood workspace.blood src viewer "$work/workspace/"
mkdir "$work/workspace/tools"
cp -R tools/web "$work/workspace/tools/"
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
cp site/install.sh "$work/dist/"
bash tools/release/gem.sh "$host" "$work/dist/$archive" "$work/dist"
bash tools/release/smoke.sh "$work/dist"
mkdir -p build/release
cp "$work"/dist/* build/release/
echo "Built and tested build/release/$archive and its Ruby gem"
