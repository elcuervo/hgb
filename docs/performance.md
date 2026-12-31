# Performance

Status: current methodology and recorded results. For the complete historical log of checkpoints and measurements, see [Optimization history](history/optimizations.md).

## Method

- Compare against CRuby 4 on identical trusted input.
- Run output/exit preflight before timing; failed comparisons are not timed.
- Unless noted, [hgb `8aff014aed`](https://github.com/elcuervo/hgb/commit/8aff014aed), built with `blood build hgb.main --release`, Blood 0.0.26, Apple clang 21 and CRuby 4.0.10 on an Apple M5 Pro (macOS arm64). The earlier scalar emission and scaled comparisons used Blood 0.0.25.
- For paired executable timing, compile once, then measure separately from compilation. Unless noted, use Hyperfine 2.0.0 without a shell, three warmups and 15 measured launches including startup.
- Report raw medians and ratios; small differences are sensitive to startup and noise. Observed wins are not a guarantee for every machine or run.
- Never pass untrusted programs to hgb, `--diff`, or the benchmark harnesses. Use fresh output directories and isolated environments for corpus harnesses.

## Ruby applications (2026-12-29)

[Run these examples](../examples/README.md#applications) or [reproduce the measurements](../bench/README.md#ruby-applications). All three matched CRuby 4.0.10 on stdout, stderr and successful exit before timing. The table reports median wall time and median peak resident memory **per process**.

| Workload | hgb mode | hgb ms | CRuby ms | hgb MiB | CRuby MiB |
| --- | --- | ---: | ---: | ---: | ---: |
| Savings · 360 monthly deposits | Native AOT | 1.377 | 5.535 | 1.75 | 11.02 |
| Latency · parse and sort 10,000 records | Native AOT | 1.502 | 9.982 | 2.14 | 11.52 |
| Shipping · 100 Rack calls | Blood interpreter | 2.313 | 5.718 | 3.72 | 11.20 |

The savings run measures mostly startup. The Rack run executes the same Ruby batch driver on both sides: 20 rounds of health, local and national quotes, bad query and missing route. It prints status, content type and joined body for every request. It does **not** measure HTTP throughput, a persistent server or an AOT-compiled Rack app. The hgb command ran first, then CRuby with `--disable-gems`, using the 3-warmup, 15-sample method above.

### Shipping over loopback HTTP

From the repository root, run the [HTTP harness](../bench/harnesses/http.rb) with CRuby 4 and a trusted hgb executable. No Rack gem, external server or Hyperfine is required.

```sh
out=$(mktemp -d)
ruby --disable-gems bench/harnesses/http.rb ./hgb "$out/http"
```

A CRuby client sends one HTTP/1.1 GET at a time, with a new TCP connection for each request. Two identical CRuby adapters listen on OS-assigned `127.0.0.1` ports. Each request launches a **fresh process** running the [same Ruby driver](../bench/harnesses/shipping_get.rb) and [shipping app](../examples/apps/shipping/app.rb), either `hgb run … --runtime blood` or `ruby --disable-gems`. Both pay for the client, loopback transport, adapter, process launch, app loading and response transfer. This measures end-to-end latency for a process-per-request setup, **not** native hgb networking, AOT, a resident Rack worker or maximum concurrent throughput.

Each round requests health, local and national quotes, an invalid zone and a missing route, in that order. Both listeners must pass a full round before warmup. Every request, including timed ones, must match the expected status (200/200/200/400/404), content type and body; child failures or stderr also abort the comparison.

By default each side runs three warmup rounds and 15 measured rounds, alternating which goes first. Set `HGB_HTTP_WARMUPS` and `HGB_HTTP_RUNS` to change these counts. The report gives median and nearest-rank p95 latency across individual requests and median requests/s across five-request rounds. `"$out/http/results.json"` records per-request nanoseconds in route order. Listener startup and response checks are outside the timer.

All 75 measured responses per interpreter matched the expected status, content type and body. The application and HTTP runs used the direct hgb release binary and CRuby with gems disabled, without a Nix launcher.

| Shipping HTTP · one process per GET | Median (ms) | p95 (ms) | Median requests/s |
| --- | ---: | ---: | ---: |
| hgb · Blood interpreter | 2.742 | 3.087 | 359.5 |
| CRuby | 6.925 | 7.266 | 144.4 |

### Rails pricing service

The [Ledger harness](../bench/harnesses/rails_batch.rb) ran on CRuby 3.4.13 and Rails 8.1.4.1 with uncached, in-memory SQLite. Only the pricing service was compiled. All three modes returned the same totals and HTTP 200 JSON bodies. Medians over nine rounds after three warmups, rotating mode order:

| Rows | Ruby dispatch (µs) | Native scalar (µs) | Native batch (µs) | Full request: Ruby / scalar / batch (µs) |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 0.122 | 0.108 | 0.070 | 353 / 392 / 344 |
| 8 | 0.512 | 0.422 | 0.107 | 320 / 328 / 323 |
| 64 | 3.609 | 2.828 | 0.508 | 358 / 353 / 349 |
| 1,024 | 55.000 | 43.625 | 5.375 | 836 / 838 / 770 |

Dispatch times cover the entire group of rows, not each row. At 1,024 rows, batching cut dispatch time by 90% but request time by only 8%. The request still queries SQLite and renders JSON in Rails. See [native service setup](guides/rails.md#compiling-a-service-on-either-runtime).

## Scalar emission: six native programs (2026-12-29)

We built the same trusted inputs with hgb `1faeafc` and `9635740`, both with default passes. The number of `let tN` declarations in generated Blood fell from **237 to 147**. These are source temporaries, not heap allocations. Both revisions and Spinel passed the CRuby 4.0.10 output and exit checks.

| Input | Temporaries before → after | Before (ms) | After (ms) | Paired hgb (ms) | Paired Spinel (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `bm_fib` | 19 → 6 | 1.038 | 0.978 | 1.036 | 13.253 |
| `bm_nqueens` | 117 → 88 | 1.659 | 1.533 | 2.005 | 4.935 |
| `bm_sieve` | 41 → 14 | 1.228 | 1.095 | 1.609 | 8.268 |
| `arrays` | 44 → 25 | 1.752 | 1.703 | 2.249 | 3.606 |
| `loop` | 14 → 12 | 1.201 | 0.968 | 1.143 | 12.576 |
| `puts` | 2 → 2 | 1.173 | 1.015 | 1.083 | 3.234 |

Before/after: median of 30 launches per binary, 15 in each order with three warmups per order. Paired: a separate run of `bench/harnesses/spinel.rb` with the six names above, Blood 0.0.25 and the Spinel release below. Times include startup. Even `puts`, with unchanged temporary count, varied substantially. These short runs do not isolate a speedup from inlining. The six pairs do not replace the 75-program record.

## Full native comparison (2026-12-29)

[All 75 measurements](../site/native.csv) come from one run of every `bm_*.rb` in [Spinel 2026.12.22.1](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) with [hgb `080510ce1f`](https://github.com/elcuervo/hgb/commit/080510ce1f) and regular CRuby 4.0.10 (`--disable-gems`, no JIT). The host was an Apple M5 Pro running macOS 27.3.1 arm64, with Blood 0.0.26 and Apple Clang 21. No local programs, scaled inputs, skips or replacement timings. Both compilers matched CRuby stdout byte for byte and exited successfully. Stderr also matched except for `bm_sort_by`, whose variable timings were checked for format and input sizes.

| 75 unmodified programs | hgb | Spinel | CRuby |
| --- | ---: | ---: | ---: |
| Geometric mean of time / hgb time | 1.00× | 2.55× | 40.64× |
| Median program launch time | 2.429 ms | 10.182 ms | 184.149 ms |
| Sum of median launch times | 940.817 ms | 2,944.262 ms | 58,692.008 ms |
| Median peak RSS | 1.77 MiB | 2.09 MiB | 11.16 MiB |
| Median executable | 148.3 KiB | 361.4 KiB | — |
| Combined executable size | 11.87 MiB | 24.82 MiB | — |

hgb had lower launch medians than Spinel on **72/75** programs and CRuby on **75/75**. Spinel led on `bm_ackermann` (31.159 vs 33.445 ms), `bm_tarai` (18.194 vs 19.487 ms) and `bm_splay` (9.376 vs 9.400 ms). Four Spinel/hgb ratios were within 5% of parity, including `bm_splay`. Small differences can change direction across runs.

hgb produced smaller unstripped executables and had lower peak resident memory than Spinel on all 75. Only `bm_csv_build` used more peak memory with hgb than with CRuby. CRuby runs the source directly, so there is no corresponding application executable.

**Launch order matters.** The [previous comparison](https://github.com/elcuervo/hgb/blob/f1f39f5dbd/site/native.csv) always launched hgb first. This run rotated hgb → Spinel → CRuby by one position in each of three Hyperfine 2.0.0 batches per program. Each engine had one warmup and five measured launches in each position. The CSV reports the median of all 15 wall times and the median of all 15 process peaks. Timings include startup but exclude compilation. Each program has equal weight in the geometric mean of paired time ratios, not a ratio of totals. Differences between runs cannot isolate compiler changes.

The benchmark name is not necessarily the operation being timed. For example, `hgb --inspect bm_range_each.rb --optimizations` reports an exact checked sum of 1,499,999,997 for 500 million terms. `bm_getivar_module`, `bm_send_bmethod` and `bm_throw` also trigger loop reductions. To measure dispatch rather than launch cost, compare multiple input sizes with a runtime-dependent result and check the generated code before attributing a difference to individual field reads or calls.

### Isolating the paired XOR reduction

In a separate before/after check with the runtime argument `600000`, `bm_setivar` went from 3.968 to 1.222 ms and `bm_structaset` from 3.954 to 1.211 ms. Both builds matched CRuby. Each median covers 16 launches, eight in each order with two warmups per order. These scaled runs are **not** part of the 75-program comparison. With an odd accumulator, [pairing identical XOR updates](guides/optimizations.md) eliminates half of the counter values and combines the other updates into one checked addition per even counter. This is not the cost of a general Ruby field write.

### Reproduce the full comparison

To reproduce with the pinned, trusted Spinel checkout in `$SPINEL_ROOT` and Hyperfine 2, run from the hgb root in Bash:

```bash
out=$(mktemp -d)
blood build hgb.main --release -o "$out/hgb"
unset RUBYOPT RUBY_YJIT_ENABLE RUBY_ZJIT_ENABLE
# Use a private environment: bm_io_wordcount creates and removes this fixed path.
test ! -e /tmp/spinel_io_wf.txt && test ! -L /tmp/spinel_io_wf.txt || exit 1
ruby --disable-gems bench/harnesses/spinel.rb "$out/hgb" "$SPINEL_ROOT" "$out/results" --ruby
```

### Matched builds before and after the merge

We built `b2d885ac01` and `8aff014aed` with Blood 0.0.26 and default passes. Both matched CRuby on exit and both streams for these seven unmodified Spinel inputs. Each cell compares medians of 30 launches per binary, 15 in each order with three warmups per order. These measurements are separate from the CSV.

| Program | Wall time (ms), before → after | Peak RSS (MiB), before → after |
| --- | ---: | ---: |
| `bm_binary_trees` | 1.749 → 1.484 | 1.92 → 1.92 |
| `bm_handle_read_loop` | 23.250 → 24.871 | 1.72 → 1.73 |
| `bm_hash_delete` | 14.784 → 14.815 | 1.75 → 1.75 |
| `bm_life` | 3.958 → 3.636 | 7.30 → 1.84 |
| `bm_ruby_xor` | 19.002 → 19.242 | 28.36 → 1.72 |
| `bm_splay` | 6.431 → 5.659 | 8.50 → 2.78 |
| `bm_tree_walker_frames` | 8.354 → 6.921 | 16.48 → 1.77 |

`bm_ruby_xor` discards 10,000 temporary strings before keeping the final result. Reclaiming those buffers cut peak RSS by 94%, but the executable grew by 16,512 bytes. The other six file sizes were unchanged. `bm_tree_walker_frames` can now release dictionary frames when recursive calls return. See [optimization guards](guides/optimizations.md).

`bm_handle_read_loop` was **7% slower**. Repeating both orders gave 22.666 → 24.533 ms. The emitted code adds buffer recycling around `grow(s)` before the loop, not inside it; these timings do not isolate the cause. Conversely, `bm_binary_trees` had identical generated Blood and machine-code text, so its shorter launch time is not evidence of an optimization.

### Throughput with runtime inputs

The [throughput harness](../bench/README.md#native-throughput-versus-spinel) checked both executables against CRuby at 1, 4 and 12 million iterations. This separate run includes the bounded residue optimization in `45835569de`, not the later paired XOR optimization. It rotated launch order and fitted a separate startup intercept for each engine and round. These are median slopes over 12 rounds after two warmups, seed 17. The last column is the median and middle half of **paired differences**, not a confidence interval.

| Loop | hgb ns/iteration | Spinel ns/iteration | CRuby ns/iteration | hgb − Spinel, ns/iteration |
| --- | ---: | ---: | ---: | ---: |
| Two dependent fields on a mutable receiver | 0.699 | 0.895 | 36.301 | −0.198 [−0.219, −0.160] |
| Multiply, XOR and remainder | 1.814 | 3.264 | 22.472 | −1.444 [−1.534, −1.347] |

At 12 million iterations the integer loop took 24.04 ms for hgb, 41.37 ms for Spinel and 276.60 ms for CRuby. The previous hgb build took 44.89 ms in the same run. This measures the optimized loop as a whole, not the cost of any one instruction.

### Indexed arithmetic

With [60 million steps and seed 42](../bench/README.md#indexed-arithmetic), `indexed.rb` printed `6405` under CRuby and both hgb builds. Disabling only `reduction` took **214.046 ms** versus **1.163 ms** with default passes (median of 15 launches in each order, three warmups per order). The index is added rather than XORed. After checking the first step and the remaining range, hgb can apply precomputed blocks of updates instead of executing each iteration. The optimized time mostly measures startup. This rewrite does not apply to the XOR loop above.

The other [local programs](../bench/programs/) also matched CRuby. Launch medians in ms (hgb / Spinel): `arrays` 2.204 / 3.704, `loop` 1.210 / 12.688, `puts` 1.665 / 3.397. None of these local inputs contribute to the 75-program result.

## Memory before and after

These **scaled** tests isolate the change in how hgb reclaims temporary objects and buffers. The template loop keeps occasional pages. hgb now discards the others at the end of each iteration, without invalidating the retained pages or their mutable strings.

| Input | Peak RSS before → after | Launch time before → after | Executable (unchanged) |
| --- | ---: | ---: | ---: |
| 10,000 template pages | 28.72 → 1.89 MiB | 9.429 → 6.637 ms | 168,435 B |
| 4 threads × 2 requests | 63.41 → 38.05 MiB | 10.423 → 9.592 ms | 418,115 B |

Both builds matched CRuby on both streams. Each value is the median of 30 launches, 15 in each order after three warmups. Peak RSS fell by **93.4%** and **40.0%** respectively. The full comparison above uses the original input sizes, not these reduced counts.

## Scaled compiler comparison (2026-12-29)

Before the memory change, optimizing string construction and collection layout cut template time by **24.1%** and CSV time by **10.7%** versus the previous build. Both improved in both launch orders. Threaded rendering and JSON were within 1% of the previous hgb build. These are four scaled inputs, not the release suite.

| Input and scale | Previous hgb (ms) | New hgb without `local,reserve` (ms) | New hgb (ms) | Spinel (ms) | Spinel time / new hgb |
| --- | ---: | ---: | ---: | ---: | ---: |
| `bm_template_render`, 10,000 pages | 12.586 | 12.707 | 9.550 | 24.272 | 2.54× |
| `bm_csv_build`, 60,000 rows | 10.351 | 10.520 | 9.244 | 19.399 | 2.10× |
| `bm_threaded_render`, 4 threads × 2 requests | 10.454 | 10.429 | 10.382 | 11.291 | 1.09× |
| `bm_json_lib_parse`, 20,000 iterations | 3.952 | 3.941 | 3.954 | 4.729 | 1.20× |

| Executable | Previous hgb (B) | New hgb (B) | Spinel (B) | hgb `__text` change (B) |
| --- | ---: | ---: | ---: | ---: |
| Template | 168,419 | 168,435 | 456,664 | +5,696 |
| CSV | 201,571 | 168,435 | 387,768 | −34,560 |
| Threaded | 418,147 | 418,115 | 804,680 | −4,160 |
| JSON | 333,747 | 333,747 | 754,520 | −1,856 |
| Median file | 267,659 | 251,091 | 605,592 | — |
| Total | 1,121,884 | 1,088,732 | 2,403,632 | −34,880 |

Executable size is not memory use. The template run's median peak RSS was **30.1 MB for hgb vs 5.2 MB for Spinel**, despite hgb's smaller executable. For threaded rendering it was 66.8 vs 115.9 MB. No hgb peak changed by more than 2% from the previous build. See [allocation and copy counts](plans/compiler-optimizations.md#allocation-evidence) for the tradeoffs.

The separate arithmetic control (`x = 42`, then `x = (x * 31 + i) % 65521` for `i` from 1 through 999, then `puts x`) shrank from 135,235 to 118,691 B; Spinel produced 153,848 B. All printed `9351`. Timing was startup-dominated and changed direction between orders. Linker maps showed why section sizes matter: the JSON code shrank without changing the aligned file size.

**Method.** Change only the counts above in trusted copies of the four inputs. Build each in a private directory with the toolchain above. The pass-off column uses `--passes bounds,forward,remainder,recursion,values,reduction,arena`; it still includes unconditional code generation changes. All five inputs passed `--diff` and all four binaries per input matched CRuby 4.0.10 on exit status and both streams, including all four thread digests. No skips. Run `hyperfine -N --warmup 3 --runs 15 ./before ./isolated ./after ./spinel`, then reverse the order. Each time is the median of all 30 launches, including startup but not compilation. File lengths and Mach-O `__text` sizes come from the timed binaries, not instrumented builds.

## Artichoke and hgb

[Artichoke](https://github.com/artichoke/artichoke/blob/trunk/ARCHITECTURE.md) runs Ruby through an interpreter with an mruby backend. It can evaluate new source at runtime and includes the `airb` REPL. hgb's native compiler needs the program up front and accepts a [smaller, statically typed subset](ruby-subset.md). The cost of compiling with hgb is paid before these timings start.

| Ruby input | hgb executable | Artichoke CLI |
| --- | ---: | ---: |
| [Hello and arithmetic](../examples/hello.rb) | 1.36 ms | 5.71 ms |
| [Fibonacci](../examples/fib.rb) | 1.17 ms | 6.15 ms |
| [4,000,000 recurrence steps](../bench/programs/loop.rb) | 1.07 ms | 83.43 ms |

Both hgb and [Artichoke nightly 2025-11-03](https://github.com/artichoke/nightly/releases/tag/nightly-2025-11-03) (`0.1.0-pre.0`) matched CRuby 4.0.10 on both streams and exited successfully before timing. Each cell is the median of 15 fresh processes after three warmups, hgb first, Hyperfine 2.0.0 without a shell. Artichoke reads and interprets the Ruby file on each launch. Startup matters on these short examples.

The compiler replaces calls to `fib` in the proven range with table lookups. It recognizes the modular recurrence in `advance` and uses precomputed powers instead of stepping through the entire loop. These are examples of specific optimizations, not a general Ruby speed ratio.

To reproduce the timings, put the pinned `artichoke` on `PATH` and run from the repository root with trusted inputs:

```sh
out=$(mktemp -d)
for file in examples/hello.rb examples/fib.rb bench/programs/loop.rb; do
  ./hgb "$file" -o "$out/program" || exit 1
  ruby --disable-gems "$file" > "$out/ref" 2> "$out/ref.err" || exit 1
  "$out/program" > "$out/native" 2> "$out/native.err" || exit 1
  artichoke "$file" > "$out/interpreted" 2> "$out/interpreted.err" || exit 1
  for exe in native interpreted; do
    cmp "$out/ref" "$out/$exe" && cmp "$out/ref.err" "$out/$exe.err" || exit 1
  done
  hyperfine -N --warmup 3 --runs 15 "$out/program" "artichoke $file"
done
```

## WebAssembly output

With Blood 0.0.26 and unwrapped Clang and wasm-ld 21.1.8 on the same Mac, `bench/programs/loop.rb` produced a 3,661-byte freestanding module with zero imports. The 7,291-byte WASI command imports `fd_write` and `proc_exit`. Sizes are uncompressed and exclude the JavaScript binding and manifests. The function returns `111912599` for `4000000`; the command prints the same value. Build both with `nix build .#web-demo` or follow the [target guide](guides/targets.md).

The [target harness](../bench/targets.mjs) measured 14.63 ns per bound call from Node 26.15.1 to WebAssembly and 11.53 ns from C to the 118,343-byte shared library (median of seven samples of 100,000 calls to `advance(1)`). A fresh WASI command took 0.061 ms with the module already compiled. These timings exclude host startup.

## RubySpec coverage

On 2026-12-31, the current compiler matched CRuby 4.0.10 on 216 complete examples (539 expectations) from [68 pinned files](guides/differential-testing.md#rubyspec-differential-checks). No compiled probe failed or differed. This selection measures the native compiler, not hirb or RubySpec as a whole.

| Area | Matched | Rejected by compiler | Not translated | Selected |
| --- | ---: | ---: | ---: | ---: |
| Integer | 73 | 19 | 60 | 152 |
| Numeric | 6 | 0 | 4 | 10 |
| Array | 54 | 41 | 86 | 181 |
| String | 78 | 100 | 102 | 280 |
| Nil | 5 | 2 | 1 | 8 |
| Total | 216 | 162 | 253 | 631 |

Rejections include missing methods such as `String#chomp!` and references to fixture constants such as `ArraySpecs`. The adapter skipped 71 examples with context hooks and 182 with other unsupported fixtures, matchers or nested bodies.

### Historical checkpoints

Both builds ran the same adapter and pinned upstream suites under CRuby 4.0.10. A 2026-12-29 checkpoint moved 24 examples into native matches: `strip`/`lstrip`/`rstrip` selectors (15), `end_with?` (5), and `start_with?` (4). Subsequent changes retained those matches and added 10: shared method fixtures (`floor`, `to_int`, `truncate`), `Integer#size` (2), `Array#first` with `%w{}`, `Array#uniq` and printing for string arrays, `Integer#divmod`, and `String#codepoints.to_a` (2). Of 253 unsupported examples, 71 require context hooks and 182 require other fixtures, matchers, or bodies. See [Differential testing](guides/differential-testing.md) for commands and the [history](history/optimizations.md) for all checkpoints.

## Reproduce

```sh
ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/coverage --coverage
ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/results bm_fib bm_nqueens bm_sieve arrays
ruby --disable-gems -I build/mspec/lib bench/harnesses/rubyspec.rb ./hgb build/ruby-spec build/rubyspec.json
```

For local compile-and-run comparisons, see [Benchmarks](guides/benchmarks.md). Pass isolation and diff commands are in [Optimization workflow](guides/optimizations.md).
