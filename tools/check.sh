#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
lane=${1:-all}
case "$lane" in
  all|compiler|native|integration) ;;
  *) echo "usage: bash tools/check.sh [compiler|native|integration]" >&2; exit 2 ;;
esac
ruby tools/release/release.rb prepare

if [ -n "${HGB_BIN:-}" ]; then
  hgb_bin=$HGB_BIN
elif command -v hgb >/dev/null 2>&1; then
  hgb_bin=$(command -v hgb)
elif [ -x "$ROOT/hgb" ]; then
  hgb_bin="$ROOT/hgb"
else
  mkdir -p "$ROOT/build"
  blood build hgb.main -o "$ROOT/build/hgb"
  hgb_bin="$ROOT/build/hgb"
fi
case "$hgb_bin" in
  /*) ;;
  */*) hgb_bin="$(cd "$(dirname "$hgb_bin")" && pwd)/$(basename "$hgb_bin")" ;;
  *) hgb_bin=$(command -v "$hgb_bin") ;;
esac

export HGB_RUNTIME_SRC=${HGB_RUNTIME_SRC:-"$ROOT/src"}
export HGB_RAILS_FRONTEND=${HGB_RAILS_FRONTEND:-"$ROOT/host/rails/extract.rb"}

printf 'hgb %s\n' "$(cat VERSION)" | diff -u - <("$hgb_bin" --version)
if [[ $lane == native || $lane == integration ]]; then
  exec bash "$ROOT/test/run.sh" "$hgb_bin" --lane "$lane"
fi
blood check src/ viewer/ tools/web/
blood lint --dead --entry hgb.main --entry viewer.main --entry web.main src/ viewer/ tools/web/

bash "$ROOT/tools/coverage.sh" "$hgb_bin" "$lane"

work=$(mktemp -d "${TMPDIR:-/tmp}/hgb-check.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

"$hgb_bin" examples/hello.rb -o "$work/hello"
"$work/hello" > "$work/hello.out"
printf 'Hello from hgb!\n42\n' | diff -u - "$work/hello.out"
"$hgb_bin" --diff
"$hgb_bin" --diff examples/fib.rb
"$hgb_bin" --diff examples/arrays.rb
"$hgb_bin" --diff examples/typed.rb
"$hgb_bin" --diff examples/apps/savings.rb -- 25000 425 30
"$hgb_bin" --diff examples/apps/latency.rb -- "$ROOT/examples/apps/requests.txt"
ruby --disable-gems examples/apps/shipping/batch.rb > "$work/shipping.expected"
"$hgb_bin" run examples/apps/shipping/batch.rb --runtime blood > "$work/shipping.actual"
diff -u "$work/shipping.expected" "$work/shipping.actual"
"$hgb_bin" --diff bench/programs/puts.rb

cat > "$work/loops.rb" <<'RUBY'
def record(values, n)
  values << n
  unless n == 0
    2
  else
    0
  end
end
seen = []
record(seen,
       9)
puts Array.new(record(seen, 1), record(seen, 0)).size
puts Array.new(record(seen, 0), record(seen, 3))
puts Array.new(record(seen, 4), record(seen, 5))[record(seen, 0)]
puts seen
a = Array.new(3, 1)
b = a
i = 0
while i < a.length do
  j = 0
  until j == i
    a[i] += 2
    j += 1
  end
  i += 1
end
b[b.size] = a[-1] + 1
puts a
puts -5 % 3
divisor = -3
puts 5 % divisor
puts -5 % divisor
puts []
puts [-9223372036854775808, 0, 9223372036854775807]
puts Array.new(4096, 0)
puts Array.new(0, 7)
puts Array.new(4097, 8)
puts Array.new(2, -9223372036854775808)
puts Array.new(3, 12)[-3]
puts Array.new(3, 12)[2]
puts Array.new(0, 12).length
puts true
puts false
RUBY
"$hgb_bin" --diff "$work/loops.rb"

cat > "$work/strings.rb" <<'RUBY'
# heading
puts 'café # "hi"' # comment
puts
puts '$name'
RUBY
"$hgb_bin" --diff "$work/strings.rb"

"$hgb_bin" --check "$ROOT/examples/typed.rb"
(
  cd "$work"
  printf 'x = 1 #: String\n' > annotated.rb
  if "$hgb_bin" --check annotated.rb > unexpected 2> diagnostic; then
  echo "expected annotated.rb type check to fail" >&2
  exit 1
  fi
  test ! -s unexpected
  grep -q '^annotated.rb:1:5: .*String.*Integer' diagnostic

  printf 'puts 1\nputs 2 +\n' > invalid.rb
  if "$hgb_bin" invalid.rb > invalid.blood 2> diagnostic; then
  echo "expected invalid.rb to fail" >&2
  exit 1
  fi
  test ! -s invalid.blood
  grep -q '^invalid.rb:2:9:' diagnostic
  if "$hgb_bin" --inspect invalid.rb > stages 2> diagnostic; then
  echo "expected --inspect on invalid.rb to fail" >&2
  exit 1
  fi
  grep -q '^invalid.rb:2:9:' diagnostic
  grep -q '^2:8 .*+' stages
  "$hgb_bin" --inspect "$ROOT/examples/fib.rb" > stages
  grep -q '^fib(Integer) -> Integer' stages
  grep -q '^priv fn rb_fib(' stages
  grep -q '^Proved:' stages
)

echo "ok: check"
