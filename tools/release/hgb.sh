#!/bin/sh
set -eu
root=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
export PATH="$root/libexec/blood:$PATH"
unset BLOOD_TOOLCHAIN
export HGB_RUNTIME_SRC="${HGB_RUNTIME_SRC:-$root/libexec/runtime}"
export HGB_RAILS_FRONTEND="$root/host/rails/extract.rb"
if [ "${0##*/}" = hirb ]; then
    set -- hirb "$@"
fi
exec "$root/libexec/hgb" "$@"
