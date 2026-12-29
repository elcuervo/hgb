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
version=$(ruby "$repo/tools/release/release.rb" version)
platform=$(ruby "$repo/tools/release/release.rb" platform "$host")
ruby=$(ruby -e 'print Gem.ruby')
work=$(mktemp -d "${TMPDIR:-/tmp}/hgb-gem.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{home,package/exe,package/libexec,package/tools/release}
tar -xzf "$archive" -C "$work" hgb/bin/hgb hgb/libexec/hgb
env -i PATH=/usr/bin:/bin HOME="$work/home" "$work/hgb/bin/hgb" --version > "$work/version"
diff -u <(printf 'hgb %s\n' "$version") "$work/version"

digest=$(shasum -a 256 < "$archive")
payload="$work/package/libexec/${digest%% *}.tar.gz"
ln "$archive" "$payload" || cp "$archive" "$payload"
cp "$repo/hgb.gemspec" "$repo/package.blood" "$work/package/"
cp -R "$repo/lib" "$work/package/"
cp "$repo/tools/release/release.rb" "$work/package/tools/release/"
cp "$repo/exe/launch.rb" "$work/package/exe/"
for command in hgb hirb; do
    install -m 755 "$repo/exe/$command" "$work/package/exe/$command"
done
(
    cd "$work/package"
    env -i PATH="${ruby%/*}:/usr/bin:/bin" HOME="$work/home" HGB_GEM_PLATFORM="$platform" \
        "$ruby" -S gem build --norc hgb.gemspec
)
mv "$work"/package/hgb-*.gem "$output/"
