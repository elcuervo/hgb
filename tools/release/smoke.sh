#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then
    echo 'usage: bash tools/release/smoke.sh RELEASE_DIRECTORY' >&2
    exit 1
fi
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
release=$(cd -- "$1" && pwd)
contract="$repo/tools/release/release.rb"
version=$(ruby "$contract" version)
ruby=$(ruby -e 'print Gem.ruby')
case $(uname -sm) in
    'Darwin arm64') host=macos-arm64 ;;
    'Linux x86_64') host=linux-x86_64 ;;
    'Linux aarch64') host=linux-arm64 ;;
    *) echo 'unsupported release host' >&2; exit 1 ;;
esac
gem_file=$("$ruby" "$contract" verify "$release" "$host")
work=$(mktemp -d "${TMPDIR:-/tmp}/hgb-smoke.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
system_path=/usr/bin:/bin
install_hgb() {
    env -i PATH="$system_path" HOME="$work/home" sh "$release/install.sh" "$@"
}

mkdir -p "$work/home" "$work/corrupt"
cp "$repo/examples/fib.rb" "$work/"
cd "$work"
install_hgb "$release"

# A damaged download must fail before extraction without breaking the install.
for archive in "$release"/hgb-*.tar.gz; do
    file=${archive##*/}
    printf 'damaged archive\n' > "corrupt/$file"
    cp "$archive.sha256" "corrupt/$file.sha256"
done
if install_hgb "$work/corrupt" > corrupt.log 2>&1; then
    echo 'installer accepted a damaged archive' >&2
    exit 1
fi
if ! grep -Fq 'checksum mismatch' corrupt.log; then
    cat corrupt.log >&2
    exit 1
fi

check_cli() {
    local label=$1
    shift
    "$@" hgb --version > "$label.version"
    diff -u <(printf 'hgb %s\n' "$version") "$label.version"
    "$@" hgb fib.rb -o "$label-fib"
    env -i PATH="$system_path" HOME="$work/home" "./$label-fib" > "$label-fib.out"
    diff -u <(printf '0\n1\n55\n6765\n') "$label-fib.out"
    printf 'n = 21\nn * 2\n' | "$@" hirb > "$label-hirb.out"
    diff -u <(printf '=> 21\n=> 42\n') "$label-hirb.out"
}
check_cli native env -i PATH="$work/home/.hgb/bin:$system_path" HOME="$work/home" HGB_CACHE=0

# Never reuse the standalone extraction or any gems installed by the caller.
mkdir -p "$work/gem-user" "$work/gem-home"
gem_env=(env -i PATH="$work/gem-home/bin:${ruby%/*}:$system_path" HOME="$work/gem-user"
    GEM_HOME="$work/gem-home" GEM_PATH="$work/gem-home" HGB_CACHE=0)
"${gem_env[@]}" "$ruby" -S gem install --norc --local --no-document --bindir "$work/gem-home/bin" "$gem_file"
"${gem_env[@]}" "$ruby" "$contract" installed "$host"
# Exercise a cold gem install from Ruby without the gem's executables on PATH.
printf 'path: fib.rb\n' > .hgb.yml
"${gem_env[@]}" PATH="$system_path" "$ruby" -rhgb -e '
    abort "wrong Ruby API version" unless Hgb::VERSION == ARGV.fetch(0)
    result = Hgb.project
    abort "#{result.stdout}\n#{result.stderr}" unless result.success? && result.report.fetch("checked") == 1
' "$version"
check_cli gem "${gem_env[@]}"

# Check the two runtime dependencies that a regular native build won't touch.
printf 'def bump(row)\n  row.update(total: row.total + 1)\nend\n' > counter.rb
if "${gem_env[@]}" "$ruby" --disable-gems -rprism -e '' 2>/dev/null; then
    "${gem_env[@]}" hgb --proof counter.rb --flow --json > flow.json
    "$ruby" --disable-gems -rjson -e 'abort unless JSON.parse(File.read("flow.json")).fetch("writes").first.fetch("verdict") == "REVIEW"'
fi
printf 'def twice(x)\n  x * 2\nend\nputs twice(4)\nputs twice(6)\n' > profile.rb
"${gem_env[@]}" hgb run profile.rb --runtime blood --profile-out calls.json > training.out
"${gem_env[@]}" hgb run profile.rb --runtime blood --profile-in calls.json -o profiled
env -i PATH="$system_path" HOME="$work/home" ./profiled > profiled.out
diff -u <(printf '8\n12\n') training.out
diff -u training.out profiled.out
read -r digest _ < "$release/hgb-$host.tar.gz.sha256"
test -x "$work/gem-user/.hgb/versions/$digest/bin/hgb"
test ! -L "$work/gem-user/.hgb/bin"
echo "hgb $version: release installer, native compile/run, hirb, gem install and profile build passed."
