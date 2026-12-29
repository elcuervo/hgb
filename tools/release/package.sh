#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# Reject a mismatched tag before fetching or building any toolchain inputs.
version=$(ruby tools/release/release.rb version)
ruby_bin=$(ruby -e 'print File.dirname(Gem.ruby)')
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
"$ruby_bin/ruby" tools/release/release.rb prepare "$work/workspace"
mkdir "$work/workspace/tools"
cp -R tools/web "$work/workspace/tools/"
cp -R "$work/inputs/pkg/." "$work/workspace/pkg"
chmod -R u+w "$work/workspace/pkg"
tar -xzf "$work/inputs/blood.tar.gz" -C "$work/hgb/libexec/blood" blood std-store LICENSE
(
    cd "$work/workspace"
    env -i PATH="$PATH" HOME="$work/home" BLOOD_CPU=generic \
        "$work/hgb/libexec/blood/blood" build hgb.main --release -o "$work/hgb/libexec/hgb"
)
install -m 755 tools/release/hgb.sh "$work/hgb/bin/hgb"
ln -s hgb "$work/hgb/bin/hirb"
install -m 644 LICENSE "$work/hgb/"
mkdir -p "$work/hgb/host/rails"
install -m 644 host/rails/{extract,lifecycle,workers,flow,flow_writes,bugs,bug_indexes,bug_replay,project,once,host,jvm_host}.rb \
    host/rails/{batch.h,jvm.c} "$work/hgb/host/rails/"

# Profile builds compile a small runtime, not the compiler or its tests.
# Use the compiler's own closed list so the two sets cannot drift.
runtime="$work/hgb/libexec/runtime"
sed -nE 's/^[[:space:]]*RuntimeSource \{ from: "([a-z_/]+\.blood)",.*/\1/p' \
    src/profile/profile_build.blood > "$work/runtime-files"
test -s "$work/runtime-files"
while IFS= read -r source; do
    mkdir -p "$runtime/${source%/*}"
    install -m 644 "src/$source" "$runtime/$source"
done < "$work/runtime-files"
(
    cd "$work/dist"
    tar -czf "$archive" -C "$work" hgb
    shasum -a 256 "$archive" > "$archive.sha256"
)
cp site/install.sh "$work/dist/"
# Keep RubyGems on the selected Ruby, not Apple's system Ruby.
export PATH="$ruby_bin:$PATH"
bash tools/release/gem.sh "$host" "$work/dist/$archive" "$work/dist"
bash tools/release/smoke.sh "$work/dist"
mkdir -p build/release
cp "$work"/dist/* build/release/
echo "Built and tested hgb $version: build/release/$archive and its Ruby gem"
