#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
ruby tools/release/release.rb prepare

HGB_BIN=${1:-${HGB_BIN:-}}
if [ -z "$HGB_BIN" ]; then
  if [ -x "$ROOT/hgb" ]; then
    HGB_BIN="$ROOT/hgb"
  elif command -v hgb >/dev/null 2>&1; then
    HGB_BIN=$(command -v hgb)
  else
    mkdir -p "$ROOT/build"
    blood build hgb.main -o "$ROOT/build/hgb"
    HGB_BIN="$ROOT/build/hgb"
  fi
fi

echo "== Blood unit tests (debug native)"
if [ "${HGB_VIEWER:-0}" = "1" ]; then
  blood test src/ viewer/
else
  blood test src/
fi

echo "== Blood unit tests (release + overflow guards)"
blood test src/ --release --guard

echo "== Blood unit tests (VM lane)"
BLOOD_TEST_VM=1 blood test src/

if [ "${HGB_SANITIZERS:-0}" = "1" ]; then
  echo "== Blood unit tests (ASan)"
  blood test src/ --asan

  echo "== Blood unit tests (UBSan)"
  blood test src/ --ubsan

  echo "== Blood unit tests (TSan)"
  blood test src/ --tsan
else
  echo "skip sanitizer lanes: set HGB_SANITIZERS=1 with an unwrapped Clang/Blood toolchain"
fi

if [[ ${2:-all} == compiler ]]; then exit 0; fi
echo "== Differential and shell test groups"
bash "$ROOT/test/run.sh" "$HGB_BIN"
