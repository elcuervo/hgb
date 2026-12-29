#!/usr/bin/env bash
# Run from the checkout with Blood, wasm-capable clang/wasm-ld, Node and Ruby.
set -eu
hgb=${1:-./hgb}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
case $(uname -s) in Darwin) ext=dylib ;; *) ext=so ;; esac

# Rejections must precede the linker. The only blood on PATH records mistakes.
mkdir "$work/forbidden"
printf '#!/bin/sh\ntouch "%s/linked"\nexit 1\n' "$work" > "$work/forbidden/blood"
chmod +x "$work/forbidden/blood"
reject_target() {
  printf '%s\n' "$3" > "$work/bad.rb"
  if PATH="$work/forbidden:$PATH" "$hgb" "$work/bad.rb" --target "$1" -o "$work/bad" 2> "$work/err"; then
    echo "unexpectedly accepted $1: $3" >&2; exit 1
  fi
  grep -F "$2" "$work/err" >/dev/null || { cat "$work/err" >&2; exit 1; }
  test ! -e "$work/linked" && test ! -e "$work/bad.json" || exit 1
}
for target in cdylib wasm wasi; do
  reject_target "$target" ARGV $'def count()\n  ARGV.length\nend\nputs count()'
  reject_target "$target" ARGV $'def seed()\n  ARGV[0].to_i\nend\nputs seed()'
  reject_target "$target" ARGV 'puts Integer(ARGV[0] || 7)'
done
for target in cdylib wasm; do
  reject_target "$target" 'at least one def' 'puts 1'
  reject_target "$target" 'Integer or bool' $'def identity(x)\n  x\nend\nputs identity("text")'
  reject_target "$target" 'arrays' $'def size()\n  [1].length\nend'
  reject_target "$target" 'I/O' $'def noisy()\n  putc 65\n  1\nend'
  reject_target "$target" 'Integer or bool' $'def fraction()\n  0.5\nend'
done

# Inference needs the calls to identity and choose. If top-level code runs,
# initialization overflows before either host gets a chance to make a call.
cat > "$work/api.rb" <<'RUBY'
def identity(x)
  x
end
def choose(condition, yes, no)
  if condition
    yes
  else
    no
  end
end
def negative(n)
  n < 0
end
def increment(n)
  n + 1
end
def remainder(n, divisor)
  n % divisor
end
def answer()
  42
end
puts identity(1)
puts choose(true, 1, 0)
puts increment(9223372036854775807)
RUBY
lib="$work/api.$ext"
wasm="$work/api.wasm"
"$hgb" "$work/api.rb" --target cdylib -o "$lib"
"$hgb" "$work/api.rb" --target wasm -o "$wasm"
cat > "$work/caller.c" <<'C'
#include <assert.h>
int main(void) {
    int64_t n = 0;
    bool b = false;
    assert(!hgbCall_identity(INT64_MIN, &n) && n == INT64_MIN);
    assert(!hgbCall_choose(false, INT64_MIN, INT64_MAX, &n) && n == INT64_MAX);
    assert(!hgbCall_negative(-1, &b) && b);
    assert(!hgbCall_negative(0, &b) && !b);
    assert(hgbCall_increment(INT64_MAX, &n) != 0 && n == INT64_MAX);
    assert(!hgbCall_increment(-1, &n) && n == 0);
    assert(!hgbCall_answer(&n) && n == 42);
    assert(hgbCall_remainder(42, 0, &n) != 0 && n == 42);
    assert(!hgbCall_remainder(INT64_MIN, -1, &n) && n == 0);
    return 0;
}
C
"${CC:-cc}" -std=c11 -include "$lib.h" "$work/caller.c" "$lib" -Wl,-rpath,"$work" -o "$work/caller"
"$work/caller"
node --input-type=module - "$wasm" "$lib" <<'JS'
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
const [wasm, lib] = process.argv.slice(2);
const module = new WebAssembly.Module(readFileSync(wasm));
assert.deepEqual(WebAssembly.Module.imports(module), []);
for (const path of [wasm, lib]) {
  const m = JSON.parse(readFileSync(path + '.json'));
  assert.equal(m.target, path === wasm ? 'wasm' : 'cdylib');
  assert.equal(m.top_level, false);
  assert.deepEqual(m.imports, []);
  const choose = m.exports.find(e => e.name === 'choose');
  const i64 = {kind: 'i64', bits: 64};
  assert.deepEqual(choose.params, [{kind: 'bool', bits: path === wasm ? 32 : 8}, i64, i64]);
  assert.deepEqual(choose.result, i64);
  assert.match(m.trap, path === wasm ? /WebAssembly.RuntimeError/ : /blood_last_trap_code/);
}
const { instantiate } = await import(pathToFileURL(wasm + '.mjs'));
const api = instantiate(module);
const min = -(1n << 63n), max = -min - 1n;
assert.equal(api.identity(min), min);
assert.equal(api.choose(false, min, max), max);
assert.equal(api.choose(true, min, max), min);
assert.equal(api.negative(-1n), true);
assert.equal(api.negative(0n), false);
assert.equal(api.answer(), 42n);
assert.throws(() => api.answer(0n), TypeError);
assert.throws(() => api.identity(1), TypeError);
assert.throws(() => api.identity(min - 1n), RangeError);
assert.throws(() => api.identity(max + 1n), RangeError);
assert.throws(() => api.choose(1, min, max), TypeError);
assert.throws(() => api.increment(max), WebAssembly.RuntimeError);
assert.equal(api.increment(-1n), 0n);
assert.throws(() => api.remainder(1n, 0n), WebAssembly.RuntimeError);
assert.equal(api.remainder(min, -1n), 0n);
JS

printf 'x = 1\n' > "$work/silent.rb"
for source in examples/fib.rb examples/typed.rb bench/programs/puts.rb "$work/silent.rb"; do
  ruby --disable-gems "$source" > "$work/ref"
  app="$work/app.wasm"
  "$hgb" "$source" --target wasi -o "$app"
  node --no-warnings --input-type=module - "$app" > "$work/output" <<'JS'
import assert from 'node:assert/strict';
import { WASI } from 'node:wasi';
import { readFileSync } from 'node:fs';
const app = process.argv[2];
const module = new WebAssembly.Module(readFileSync(app));
const manifest = JSON.parse(readFileSync(app + '.json'));
assert.equal(manifest.top_level, true);
assert.deepEqual(WebAssembly.Module.imports(module).map(i => i.module + '.' + i.name).sort(), manifest.imports.sort());
const wasi = new WASI({version: 'preview1', args: ['app'], returnOnExit: true});
assert.equal(wasi.start(new WebAssembly.Instance(module, wasi.getImportObject())), 0);
JS
  cmp "$work/ref" "$work/output"
done
