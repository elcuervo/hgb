# Loop, array and output benchmarks

For **native output coverage**, run `ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/coverage --coverage`. This runs trusted code without a timeout. Use an isolated environment: the pinned `bm_io_wordcount` creates and deletes `/tmp/spinel_io_wf.txt`. The harness checks every `benchmark/bm_*.rb` and compares accepted programs with CRuby 4, including exit success and both raw output streams. `summary.json` distinguishes rejected files, execution failures, byte-exact matches and timing-only comparisons. The gate requires every file to pass. Only `bm_sort_by.rb` may vary on stderr: CRuby must produce different elapsed times on two runs with identical stdout, and every timing line must have the matching checksum size in order and a finite nonnegative reading. Missing lines, warnings, reordered sizes or any other stderr mismatch fail. `--diff` remains byte-exact.

Compare trusted, unmodified Spinel benchmarks on CRuby 4 with `ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/results bm_fib bm_nqueens bm_sieve arrays`. The output directory must not exist. With `blood` and `hyperfine` on PATH, this checks both native executables against CRuby before measuring process wall time (3 warmups, 15 samples, compilation excluded). See `summary.json` and each case's `hyperfine.json`; failed comparisons are not timed.

To time regular CRuby too, use `ruby --disable-gems bench/harnesses/spinel.rb ./hgb /path/to/spinel build/results --ruby` with Hyperfine 2. Without names this selects all upstream `bm_*.rb` files. Each of three batches rotates the commands one place. Each engine gets one warmup and five measurements per batch. The runner pools all 15 measurements per engine before taking medians. See the [full comparison](../performance.md#full-native-comparison-2026-12-29).

`bench/programs/puts.rb` prints 50,000 integers. For `puts Array.new(count, value)`, hgb formats one line and repeats it in batches of at most 8 KiB, without allocating the array. Immediate `.length`, `.size` and indexed reads of a filled array also avoid the allocation. Arrays stored in variables or passed to methods retain normal aliasing. Compare output with `hgb --diff bench/programs/puts.rb` before timing with stdout redirected away from the terminal.

`bench/programs/loop.rb` runs four million dependent integer updates. `bench/programs/arrays.rb` grows a 500,000-element array and updates and sums it six times. Compile each file once, then time the executables separately from compilation. For example, with Spinel, Ruby and Hyperfine on `PATH`:

```sh
nix build
mkdir -p build
for name in loop arrays puts; do
  file=bench/programs/$name.rb
  ./result/bin/hgb "$file" -o build/hgb-$name
  spinel "$file" -o build/spinel-$name
  hyperfine -N --warmup 2 --runs 10 "build/hgb-$name" "build/spinel-$name" "ruby $file" "ruby --yjit $file"
done
```

See [Performance](../performance.md) for the current recorded comparison.
