# WebAssembly and libraries

```sh
./hgb bench/programs/puts.rb --target wasi -o print.wasm
./hgb bench/programs/loop.rb --target wasm -o loop.wasm
./hgb bench/programs/loop.rb --target cdylib -o libloop.dylib
```

WASI Preview 1 runs the program's top level. The other targets export top-level methods (Integer and bool signatures, no array pool); calls at the top level constrain inference but are not run. All three reject `ARGV`. Use `BLOOD_CC` and `BLOOD_WASM_LD` for a wasm-capable Clang and wasm-ld outside the Nix toolchain. Each target writes `OUTPUT.json` describing the public ABI and trap protocol.

```js
import { readFileSync } from 'node:fs';
import { instantiate } from './loop.wasm.mjs';
const api = instantiate(readFileSync('loop.wasm'));
console.log(api.advance(4000000n)); // 111912599n
```

The JS binding takes BigInt or boolean, discards a trapped instance and rethrows without retrying the call. Include `libloop.dylib.h` from C and check the return code of `hgbCall_advance(4000000, &result)` before reading the `int64_t` result. Use `.so` on Linux. `node --no-warnings bench/targets.mjs ./hgb` measures build, startup and calls separately.
