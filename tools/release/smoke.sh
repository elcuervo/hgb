#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then
    echo 'usage: bash tools/release/smoke.sh RELEASE_DIRECTORY' >&2
    exit 1
fi
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
release=$(cd -- "$1" && pwd)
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

path="$work/home/.hgb/bin:$system_path"
env -i PATH="$path" HOME="$work/home" HGB_CACHE=0 hgb fib.rb -o fib
env -i PATH="$system_path" HOME="$work/home" ./fib > fib.out
diff -u <(printf '0\n1\n55\n6765\n') fib.out
printf 'n = 21\nn * 2\n' | env -i PATH="$path" HOME="$work/home" hirb > hirb.out
diff -u <(printf '=> 21\n=> 42\n') hirb.out

mkdir -p "$work/gem-home"
gem install --local --no-document --install-dir "$work/gem-home" --bindir "$work/gem-home/bin" "$release"/hgb-*.gem
gem_path="$work/gem-home/bin:$system_path"
env -i PATH="$gem_path" GEM_HOME="$work/gem-home" HOME="$work/home" HGB_CACHE=0 hgb fib.rb -o gem-fib
env -i PATH="$system_path" HOME="$work/home" ./gem-fib > gem-fib.out
diff -u <(printf '0\n1\n55\n6765\n') gem-fib.out
printf 'n = 21\nn * 2\n' | env -i PATH="$gem_path" GEM_HOME="$work/gem-home" HOME="$work/home" hirb > gem-hirb.out
diff -u <(printf '=> 21\n=> 42\n') gem-hirb.out
echo 'Release installer, native compile/run, hirb, and gem install passed.'
