# Performance

Status: current methodology and recorded results. For the complete historical log of checkpoints and measurements, see [Optimization history](history/optimizations.md).

## Method

- Compare against CRuby 4 on identical trusted input.
- Run output/exit preflight before timing; failed comparisons are not timed.
- For paired executable timing, compile once, then measure separately from compilation (process startup included unless stated otherwise). The recorded runs used Apple M5 Pro, Blood 0.0.25, Apple clang 21, Hyperfine 2.0.0, three warmups, and 15 measured samples.
- Report raw medians and ratios; small differences are sensitive to startup and noise. Observed wins are not a guarantee for every machine or run.
- Never pass untrusted programs to hgb, `--diff`, or the benchmark harnesses. Use fresh output directories and isolated environments for corpus harnesses.

## Current native comparison (2026-12-28)

Both compilers passed CRuby 4.0.10 preflight on all 75 unmodified [Spinel 2026.12.22.1 programs](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) and the local `arrays`, `loop` and `puts` workloads. All stdout matched byte for byte; only `bm_sort_by` needed the runner's variable timing check on stderr.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Spinel release | 75/75 | 2.42× | 1.67× | 809.399 | 2446.003 |
| Local | 3/3 | 4.37× | 3.09× | 3.910 | 20.442 |
| Combined | 78/78 | 2.48× | 1.74× | 813.308 | 2466.445 |

One loss in the complete run, `bm_setivar_object` (6.118 vs 6.012 ms), was rebuilt and remeasured after the XOR optimization at 1.224 vs 5.765 ms; the table uses that pair and retains the other 77 measurements whose generated Blood was byte-identical. Nine wins were under 5%; the narrowest was `bm_setivar` at 6.370 vs 6.392 ms.

## RubySpec coverage (historical checkpoint)

Both builds ran the same adapter and pinned upstream suites under CRuby 4.0.10. The 68-file, 631-example checkpoint moved 24 examples into native matches: `strip`/`lstrip`/`rstrip` selectors (15), `end_with?` (5), and `start_with?` (4). The 206 matching examples exercise 503 expectations. Of 253 unsupported examples, 71 require context hooks and 182 require other fixtures, matchers, or bodies. See [Differential testing](guides/differential-testing.md) for commands and the [history](history/optimizations.md) for all checkpoints.

## Reproduce

```sh
ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/coverage --coverage
ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/results bm_fib bm_nqueens bm_sieve arrays
ruby --disable-gems bench/harnesses/rubyspec.rb ./hgb build/ruby-spec build/rubyspec.json
```

For local compile-and-run comparisons, see [Benchmarks](guides/benchmarks.md). Pass isolation and diff commands are in [Optimization workflow](guides/optimizations.md).
