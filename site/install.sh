#!/bin/sh
# Install a release or explicitly build the development version with Nix.
set -eu

die() { echo "hgb: $*" >&2; exit 1; }

install_hgb() {
    usage='usage: sh install.sh [RELEASE_DIRECTORY | --version vMAJOR.MINOR.PATCH | --source]'
    source_build=no
    releases=https://github.com/elcuervo/hgb/releases
    base=$releases/latest/download
    directory=
    case $# in
        0) ;;
        1)
            case $1 in
                --source) source_build=yes ;;
                ''|-*) die "$usage" ;;
                *) directory=$1 ;;
            esac
            ;;
        2)
            [ "$1" = --version ] || die "$usage"
            case $2 in
                *[!A-Za-z0-9.-]*) die "invalid release tag: $2" ;;
                v[0-9]*) base=$releases/download/$2 ;;
                *) die "invalid release tag: $2" ;;
            esac
            ;;
        *) die "$usage" ;;
    esac
    case $(uname -sm) in
        'Darwin arm64') host=macos-arm64 ;;
        'Linux x86_64') host=linux-x86_64 ;;
        'Linux aarch64') host=linux-arm64 ;;
        *) die 'supported hosts: Apple Silicon macOS and glibc Linux (x86-64 or arm64)' ;;
    esac
    file=hgb-$host.tar.gz
    root=${HOME:?}/.hgb
    umask 077
    mkdir -p "$root/versions"
    if [ -e "$root/bin" ] && [ ! -L "$root/bin" ]; then
        die "refusing to replace $root/bin"
    fi
    if [ "$source_build" = yes ]; then
        command -v nix >/dev/null || die 'the source build needs Nix: https://nixos.org/download/'
        nix --extra-experimental-features 'nix-command flakes' build --refresh \
            --out-link "$root/versions/source" github:elcuervo/hgb#hgb
        ln -sfn versions/source/bin "$root/bin"
        echo "Installed the development build of hgb and hirb. Add this line to your shell profile:"
        echo 'export PATH="$HOME/.hgb/bin:$PATH"'
        return
    fi
    stage=$(mktemp -d "$root/.install.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    trap 'exit 1' HUP INT TERM

    if [ -n "$directory" ]; then
        cp "$directory/$file" "$directory/$file.sha256" "$stage/"
    else
        for asset in "$file" "$file.sha256"; do
            curl --proto '=https' --proto-redir '=https' -fsSL "$base/$asset" -o "$stage/$asset" ||
                die "could not download $base/$asset"
        done
    fi
    cd "$stage"
    if command -v sha256sum >/dev/null 2>&1; then
        sum=$(sha256sum "$file")
    else
        sum=$(shasum -a 256 "$file")
    fi
    [ "$sum" = "$(cat "$file.sha256")" ] || die "checksum mismatch for $file"
    version=versions/${sum%% *}
    if [ ! -d "$root/$version" ]; then
        tar -xzf "$file"
        [ -x hgb/bin/hgb ] && [ -x hgb/bin/hirb ] && [ -x hgb/libexec/hgb ] && [ -x hgb/libexec/blood/blood ] || die 'incomplete package'
        mv hgb "$root/$version"
    fi
    ln -sfn "$version/bin" "$root/bin"
    echo "Installed hgb and hirb for $host. Add this line to your shell profile:"
    echo "export PATH=\"\$HOME/.hgb/bin:\$PATH\""
}

install_hgb "$@"
