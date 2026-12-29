#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GROUP=""
LANE=all
EXTERNAL=0
TARGETS=0
HGB_BIN=${HGB_BIN:-}

while [ $# -gt 0 ]; do
  case "$1" in
    --group) GROUP=${2:?--group requires a name}; shift 2 ;;
    --lane) LANE=${2:?--lane requires a name}; shift 2 ;;
    --external) EXTERNAL=1; shift ;;
    --targets) TARGETS=1; shift ;;
    -h|--help)
      echo "usage: test/run.sh [HGB] [--group language|runtime|optimizations|rails|projects|targets] [--lane native|integration] [--external] [--targets]"
      exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) HGB_BIN=$1; shift ;;
  esac
done

if [ -z "$HGB_BIN" ]; then
  if [ -x "$ROOT/hgb" ]; then
    HGB_BIN="$ROOT/hgb"
  elif command -v hgb >/dev/null 2>&1; then
    HGB_BIN=$(command -v hgb)
  else
    echo "hgb binary not found; pass HGB or build ./hgb first" >&2
    exit 2
  fi
fi
case "$HGB_BIN" in
  /*) ;;
  */*) HGB_BIN="$(cd "$(dirname "$HGB_BIN")" && pwd)/$(basename "$HGB_BIN")" ;;
  *) HGB_BIN=$(command -v "$HGB_BIN") ;;
esac
if [ ! -x "$HGB_BIN" ]; then
  echo "hgb binary is not executable: $HGB_BIN" >&2
  exit 2
fi
export HGB_BIN

cd "$ROOT"

run_ruby() {
  local file=$1; shift
  echo "== $file"
  # Compiler diagnostics include UTF-8 source and tree connectors even when
  # the build sandbox has only the C locale. Match the compiler's CRuby oracle.
  ruby --disable-gems -EUTF-8 "$ROOT/test/$file" "$@"
}

run_group() {
  local group=$1
  case "$group" in
    language)
      for name in syntax core strings text_selectors lists records objects modules blocks poly visitors value_objects files csv visibility; do
        run_ruby "language/$name.rb" "$HGB_BIN"
      done
      ;;
    runtime)
      run_ruby "runtime/runtime_values.rb" "$HGB_BIN"
      run_ruby "runtime/runtime_loops.rb" "$HGB_BIN"
      for name in iteration integers numeric float_reads threads output kernels geometry field_steps hash_counts graphs; do
        run_ruby "runtime/$name.rb" "$HGB_BIN"
      done
      ;;
    optimizations)
      for name in affine dense dense_sweep rectangular scalar_updates inline sparse wide unroll scans text_fast buffers collections arena array_pool; do
        run_ruby "optimizations/$name.rb" "$HGB_BIN"
      done
      run_ruby "optimizations/sort.rb" "$HGB_BIN" "$ROOT/bench/harnesses/spinel.rb"
      ;;
    rails)
      run_ruby "rails/rails.rb" "$HGB_BIN" "$ROOT/host/rails/replay.rb"
      run_ruby "rails/workers.rb" "$HGB_BIN"
      run_ruby "rails/flow.rb" "$HGB_BIN"
      for file in test/rails/bugs*.rb; do run_ruby "${file#test/}" "$HGB_BIN"; done
      run_ruby "rails/rack.rb" "$HGB_BIN"
      ;;
    projects)
      run_ruby "projects/project.rb" "$HGB_BIN"
      run_ruby "projects/audit.rb" "$HGB_BIN"
      run_ruby "projects/sarif.rb" "$HGB_BIN"
      run_ruby "projects/ruby_api.rb" "$HGB_BIN"
      run_ruby "projects/native_cache.rb" "$HGB_BIN"
      ;;
    targets)
      run_ruby "targets/render.rb" "$HGB_BIN"
      ;;
    *)
      echo "unknown test group: $group" >&2
      exit 2
      ;;
  esac
}

run_shell_default() {
  for script in profile.sh blood_boot.sh optimizations.sh; do
    echo "== scripts/$script"
    bash "$ROOT/test/scripts/$script" "$HGB_BIN"
  done
}

run_external() {
  if [ -n "${CHATWOOT_ROOT:-}" ]; then
    run_ruby "external/chatwoot.rb" "$CHATWOOT_ROOT"
    run_ruby "external/chatwoot_imports.rb" "$CHATWOOT_ROOT"
  else
    echo "skip external/chatwoot*.rb: set CHATWOOT_ROOT to a trusted pinned Chatwoot checkout"
  fi
  if [ "${HGB_RAILS_BOOT:-0}" = "1" ]; then
    run_ruby "external/rails_boot.rb" "$HGB_BIN"
  else
    echo "skip external/rails_boot.rb: set HGB_RAILS_BOOT=1 with Rails 8.1 and required gems installed"
  fi
}

if [ "$TARGETS" = "1" ]; then
  echo "== scripts/targets.sh"
  bash "$ROOT/test/scripts/targets.sh" "$HGB_BIN"
  exit 0
fi

if [ "$EXTERNAL" = "1" ]; then
  run_external
  exit 0
fi

if [ -n "$GROUP" ]; then
  run_group "$GROUP"
  exit 0
fi

case "$LANE" in
  all|native|integration) ;;
  *) echo "unknown test lane: $LANE" >&2; exit 2 ;;
esac

run_integration() {
  for group in rails projects targets; do run_group "$group"; done
}

if [[ $LANE == integration ]]; then
  run_integration
elif [ "${HGB_PARALLEL:-0}" = 1 ]; then
  # These suites build in private temporary directories. Keep timed
  # process tests and shell harnesses out of the longest compiler lane.
  run_group optimizations & opt=$!
  run_group runtime & runtime=$!
  (run_group language; if [[ $LANE == all ]]; then run_integration; fi) & rest=$!
  status=0
  for pid in "$opt" "$runtime" "$rest"; do
    wait "$pid" || status=$?
  done
  if [ "$status" -ne 0 ]; then exit "$status"; fi
else
  for group in language runtime optimizations; do run_group "$group"; done
  if [[ $LANE == all ]]; then run_integration; fi
fi
if [[ $LANE != native ]]; then run_shell_default; fi
