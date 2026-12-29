# Performance

Status: current methodology and recorded results. For the complete historical log of checkpoints and measurements, see [Optimization history](history/optimizations.md).

## Method

- Compare against CRuby 4 on identical trusted input.
- Run output/exit preflight before timing; failed comparisons are not timed.
- For paired executable timing, compile once, then measure separately from compilation (process startup included unless stated otherwise). The recorded runs used Apple M5 Pro, Blood 0.0.25, Apple clang 21, Hyperfine 2.0.0, three warmups, and 15 measured samples.
- Report raw medians and ratios; small differences are sensitive to startup and noise. Observed wins are not a guarantee for every machine or run.
- Never pass untrusted programs to hgb, `--diff`, or the benchmark harnesses. Use fresh output directories and isolated environments for corpus harnesses.

## Ruby applications (2026-12-29)

[Run these examples](../examples/README.md#applications) or [reproduce the measurements](../bench/README.md#ruby-applications). All three matched CRuby 4.0.10 on stdout, stderr and successful exit before timing. The table reports median wall time and median peak resident memory **per process**.

| Workload | hgb mode | hgb ms | CRuby ms | hgb MiB | CRuby MiB |
| --- | --- | ---: | ---: | ---: | ---: |
| Savings · 360 monthly deposits | Native AOT | 1.316 | 5.557 | 1.75 | 11.03 |
| Latency · parse and sort 10,000 records | Native AOT | 1.627 | 9.936 | 2.14 | 11.52 |
| Shipping · 100 Rack calls | Blood interpreter | 2.631 | 5.619 | 3.72 | 11.20 |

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

On an Apple M5 Pro (macOS arm64), all 75 measured responses per interpreter matched the expected status, content type and body. The application and HTTP runs used the direct hgb `48170492ac` release binary and CRuby 4.0.10 with gems disabled. The earlier Nix-wrapped run included an extra launcher on every request, so its latency is not a like-for-like baseline.

| Shipping HTTP · one process per GET | Median (ms) | p95 (ms) | Median requests/s |
| --- | ---: | ---: | ---: |
| hgb · Blood interpreter | 2.773 | 3.123 | 360.1 |
| CRuby | 6.938 | 7.332 | 143.3 |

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

Before/after: median of 30 launches per binary, 15 in each order with three warmups per order. Paired: a separate run of `bench/harnesses/spinel.rb` with the six names above, using the machine, toolchain and Spinel release below. Times include startup. Even `puts`, with unchanged temporary count, varied substantially. These short runs do not isolate a speedup from inlining. The six pairs do not replace the 75-program record.

## Full native comparison (2026-12-29)

[All 75 native pairs](../site/native.csv) come from a single run of [Spinel 2026.12.22.1](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) against hgb `48170492ac` on macOS arm64 with Blood 0.0.25. No local programs, scaled inputs, skips or replacement timings. Both compilers matched CRuby 4.0.10 stdout byte for byte and exited successfully. Stderr also matched except for `bm_sort_by`, whose variable timings were checked for the expected format and input sizes.

| 75 unmodified programs | hgb | Spinel | Lower for hgb |
| --- | ---: | ---: | ---: |
| Sum of median launch times | 1,250.756 ms | 4,565.614 ms | 71/75 |
| Median executable | 148.3 KiB | 361.4 KiB | 75/75 |
| Combined executable size | 11.78 MiB | 24.82 MiB | — |
| Median peak RSS | 1.77 MiB | 2.09 MiB | 70/75 |

The geometric mean of **Spinel time / hgb time** was **2.47×** and the median ratio **1.81×**. Each program has equal weight. The runner timed hgb first. Seven pairs were within 5% of parity. Spinel was faster on `bm_getivar_module`, `bm_send_bmethod`, `bm_throw` and `bm_wordfreq`. Both medians were under 2 ms in all four cases.

**Startup and launch order matter.** In the [previous comparison](https://github.com/elcuervo/hgb/blob/48170492ac/site/native.csv) of hgb `a194338155` and the same Spinel release, hgb won 60/75. Retiming those 15 losses with the same binaries, 15 launches in each order, changed 14 winners. No original loss favored Spinel in both orders. These are separate runs, not evidence of a compiler-wide speedup between revisions.

The benchmark name is not necessarily the operation being timed. For example, `hgb --inspect bm_range_each.rb --optimizations` reports an exact checked sum of 1,499,999,997 for 500 million terms. `bm_getivar_module`, `bm_send_bmethod` and `bm_throw` also trigger loop reductions. To measure dispatch rather than launch cost, compare multiple input sizes with a runtime-dependent result and check the generated code before attributing a difference to individual field reads or calls.

File lengths are for the executables as built, with no additional stripping. Peak RSS is the median of the 15 process peaks, then the median across programs. In `bm_ao_render`, hgb now reclaims temporary vectors after each pixel without invalidating the scene's long-lived vectors. Peak RSS fell from **183.39 to 2.28 MiB** (Spinel: 2.42 MiB). The largest remaining memory gap is `bm_ruby_xor`: 28.36 MiB for hgb vs 2.17 MiB for Spinel.

To reproduce with the pinned, trusted Spinel checkout in `$SPINEL_ROOT` and Hyperfine 2, run from the hgb root in Bash:

```bash
out=$(mktemp -d)
files=("$SPINEL_ROOT"/benchmark/bm_*.rb)
names=("${files[@]##*/}")
ruby --disable-gems bench/harnesses/spinel.rb ./hgb "$SPINEL_ROOT" "$out/pairs" "${names[@]%.rb}"
```

### Throughput with runtime inputs

The [paired harness](../bench/README.md#native-throughput-versus-spinel) checks both executables against CRuby at 1, 4 and 12 million iterations. It alternates launch order and fits a separate startup intercept for each compiler and round. These are median slopes over 12 rounds after two warmups, seed 17. The last column is the median and middle half of **paired differences**, not a confidence interval.

| Loop | hgb ns/iteration | Spinel ns/iteration | hgb − Spinel, ns/iteration |
| --- | ---: | ---: | ---: |
| Two dependent fields on a mutable receiver | 0.695 | 0.900 | −0.205 [−0.242, −0.199] |
| Multiply, XOR and remainder | 3.554 | 3.293 | +0.275 [+0.237, +0.439] |

Spinel's advantage on the integer loop grows with input size: at 12 million iterations the launch medians were 44.83 ms for hgb and 41.60 ms for Spinel. This measures the optimized loop as a whole, not the cost of any one instruction.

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
| [Hello and arithmetic](../examples/hello.rb) | 1.11 ms | 5.59 ms |
| [Fibonacci](../examples/fib.rb) | 1.60 ms | 5.84 ms |
| [4,000,000 recurrence steps](../bench/programs/loop.rb) | 1.08 ms | 81.97 ms |

Apple M5 Pro, macOS arm64, Blood 0.0.25 and [Artichoke nightly 2025-11-03](https://github.com/artichoke/nightly/releases/tag/nightly-2025-11-03) (`0.1.0-pre.0`). Both matched CRuby 3.4.13 stdout and exited successfully before timing. Each cell is the median of 15 fresh processes after three warmups, hgb first, Hyperfine 2.0.0 without a shell. Artichoke reads and interprets the Ruby file on each launch. Startup matters on these short examples.

The compiler replaces calls to `fib` in the proven range with table lookups. It recognizes the modular recurrence in `advance` and uses precomputed powers instead of stepping through the entire loop. These are examples of specific optimizations, not a general Ruby speed ratio.

To reproduce the timings, put the pinned `artichoke` on `PATH` and run from the repository root with trusted inputs:

```sh
out=$(mktemp -d)
for file in examples/hello.rb examples/fib.rb bench/programs/loop.rb; do
  ./hgb "$file" -o "$out/program" || exit 1
  ruby --disable-gems "$file" > "$out/ref" || exit 1
  "$out/program" > "$out/native" && cmp "$out/ref" "$out/native" || exit 1
  artichoke "$file" > "$out/interpreted" && cmp "$out/ref" "$out/interpreted" || exit 1
  hyperfine -N --warmup 3 --runs 15 "$out/program" "artichoke $file"
done
```

## WebAssembly output

With Blood 0.0.25 and unwrapped Clang and wasm-ld 21.1.8 on the same Mac, `bench/programs/loop.rb` produced a 3,661-byte freestanding module with zero imports. The 15,622-byte WASI command imports `fd_write` and `proc_exit`. Sizes are uncompressed and exclude the JavaScript binding and manifests. The function returns `111912599` for `4000000`; the command prints the same value. Build both with `nix build .#web-demo` or follow the [target guide](guides/targets.md).

## RubySpec coverage

On 2026-12-29, hgb `a194338155` matched CRuby 4.0.10 on 206 complete examples (503 expectations) from [68 pinned files](guides/differential-testing.md#rubyspec-differential-checks). No compiled probe failed or differed. This selection measures the native compiler, not hirb or RubySpec as a whole.

| Area | Matched | Rejected by compiler | Not translated | Selected |
| --- | ---: | ---: | ---: | ---: |
| Integer | 67 | 25 | 60 | 152 |
| Numeric | 6 | 0 | 4 | 10 |
| Array | 52 | 43 | 86 | 181 |
| String | 76 | 102 | 102 | 280 |
| Nil | 5 | 2 | 1 | 8 |
| Total | 206 | 172 | 253 | 631 |

Rejections include missing methods such as `String#chomp!` and references to fixture constants such as `ArraySpecs`. The adapter skipped 71 examples with context hooks and 182 with other unsupported fixtures, matchers or nested bodies.

### Historical checkpoint

Both builds ran the same adapter and pinned upstream suites under CRuby 4.0.10. The 68-file, 631-example checkpoint moved 24 examples into native matches: `strip`/`lstrip`/`rstrip` selectors (15), `end_with?` (5), and `start_with?` (4). The 206 matching examples exercise 503 expectations. Of 253 unsupported examples, 71 require context hooks and 182 require other fixtures, matchers, or bodies. See [Differential testing](guides/differential-testing.md) for commands and the [history](history/optimizations.md) for all checkpoints.

## Reproduce

```sh
ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/coverage --coverage
ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/results bm_fib bm_nqueens bm_sieve arrays
ruby --disable-gems -I build/mspec/lib bench/harnesses/rubyspec.rb ./hgb build/ruby-spec build/rubyspec.json
```

For local compile-and-run comparisons, see [Benchmarks](guides/benchmarks.md). Pass isolation and diff commands are in [Optimization workflow](guides/optimizations.md).
