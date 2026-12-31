# Benchmarks

- `programs/` — Ruby inputs compiled by hgb: `arrays.rb`, `loop.rb`, `puts.rb`, `dispatch.rb`, `integer.rb`, `indexed.rb`.
- `harnesses/` — runners: `spinel.rb` (output coverage and paired benchmarking), `throughput.rb` (native scaling), `applications.rb` (Ruby applications), `http.rb` (loopback requests), `rubyspec.rb` (RubySpec differential adapter), `rails_batch.rb` (native batch timing inside a Rails host).
- `targets.mjs` — WASM/cdylib build, startup, and call measurements.

Rules:

- Only run trusted programs; `--diff`/harnesses execute code on your machine.
- Keep generated reports and executables under ignored `build/` directories or fresh temporary paths; never commit outputs.
- Compare against CRuby 4 on identical input, check output/exit before timing, and report raw medians with warmups/sample counts.

With Hyperfine 2, a successful paired `spinel.rb` run writes `native.csv` in the output directory, one row per requested program. For both executables it records median launch time (ms), file size (bytes), and median peak resident memory (bytes) from the same 15 timed launches after 3 warmups. Failed pairs prevent export. Hyperfine 1.x still produces timing results without a CSV.

For a three-way comparison use `ruby --disable-gems bench/harnesses/spinel.rb ./hgb "$SPINEL_ROOT" build/results --ruby` on a quiet machine with Hyperfine 2 and CRuby 4 without JIT. This runs every `benchmark/bm_*.rb`; append names to select a subset. Use an isolated host: `bm_io_wordcount` writes and removes `/tmp/spinel_io_wf.txt`. Each engine runs first, second and third once, with a warmup and five timed launches per position. The CSV adds `ruby_ms` and `ruby_rss_bytes` from the same 15 launches; interpreter size is not an application binary size.

To regenerate the CSV without executing any programs, keep `summary.json`, each case's `hyperfine*.json`, and both original binaries together and run `ruby --disable-gems bench/harnesses/spinel.rb --export build/results`.

## Indexed arithmetic

`programs/indexed.rb` takes a step count and a seed. It scales the arithmetic control in [Performance](../docs/performance.md) without baking either input into the executable. Unlike `integer.rb`, it adds the index rather than mixing it in with XOR. Compare a previous and current hgb build with default passes, or disable `reduction` to isolate the rewrite. Keep compilation outside the timer.

```sh
set -eu
out=$(mktemp -d)
file=bench/programs/indexed.rb
./hgb "$file" --passes reserve,bounds,forward,remainder,recursion,values,local,arena -o "$out/scalar"
./hgb "$file" -o "$out/jump"
ruby --disable-gems "$file" 60000000 42 > "$out/ref" 2> "$out/ref.err"
for exe in scalar jump; do
  "$out/$exe" 60000000 42 > "$out/result" 2> "$out/result.err"
  cmp "$out/ref" "$out/result"
  cmp "$out/ref.err" "$out/result.err"
done
hyperfine -N --warmup 3 --runs 15 --export-json "$out/forward.json" "$out/scalar 60000000 42" "$out/jump 60000000 42"
hyperfine -N --warmup 3 --runs 15 --export-json "$out/reverse.json" "$out/jump 60000000 42" "$out/scalar 60000000 42"
```

## Native throughput versus Spinel

Use CRuby 4, Blood and a trusted, built Spinel checkout containing `bin/spinel`. From the repository root, set `spinel` to that checkout. No Hyperfine is needed. Each output directory must be new.

```sh
out=$(mktemp -d)
# Fast correctness and reporting smoke, not a performance comparison
ruby --disable-gems bench/harnesses/throughput.rb ./hgb "$spinel" "$out/smoke" \
  --sizes 1000,4000,12000 --rounds 2 --warmups 0
# Measurement (defaults shown)
ruby --disable-gems bench/harnesses/throughput.rb ./hgb "$spinel" "$out/native" \
  --sizes 1000000,4000000,12000000 --rounds 12 --warmups 2 --seed 17
```

`dispatch.rb` calls one receiver per iteration, updating two dependent integer fields. `integer.rb` mixes the index into a modular recurrence. Both read the iteration count and initial state from `ARGV` and print the final checksum. Each compiler builds each source **once**. Before timing, both binaries must exit successfully and match CRuby's stdout and stderr byte for byte at every size.

Add `--ruby` to time the same CRuby interpreter used for validation (`--disable-gems`, no JIT enabled by the harness). `--baseline /path/to/old/hgb` includes a previous compiler build and reports paired differences against it. Run on a quiet host with no competing builds. Clear `RUBYOPT` and `RUBY_YJIT_ENABLE` before comparing interpreter performance.

Each round launches every engine at every size, measuring monotonic wall time from spawn through exit with output discarded and exit success required. Engine order alternates across sizes. The next round reverses the entire sequence, then the size and engine orders rotate for the next pair. Use an even number of timed rounds and at least three increasing sizes. Warmup rounds are discarded.

`summary.json` retains compiler paths, arguments, CRuby outputs, ordered raw samples in nanoseconds, per-size launch medians and per-round slopes. Each slope fits `wall_ns = intercept + iterations × cost` separately for one binary in one round. The intercept absorbs constant startup costs; variable startup, scheduling and nonlinear scaling still affect the estimate. Check the launch medians for roughly linear growth and increase the size range if the slope is near zero or negative.

The table shows median nanoseconds per iteration and the middle half of the round estimates (quartiles, **not** confidence limits). The last row summarizes **within-round** hgb minus Spinel slopes. If its interval crosses zero, treat the direction as unsettled. These measure optimized loops, not isolated call or field access latency: either compiler may inline calls or keep fields in registers. They supplement, not replace, the 75-program launch comparison.

## Project compatibility and speed

Run the [project testbed](harnesses/projects.rb) from the repository root on trusted inputs. Use a fresh private directory for each report. The locked gems are separate from the default test suite.

```sh
nix develop
blood build hgb.main --release -o hgb
export GEM_HOME="$PWD/build/project-gems"
BUNDLE_PATH__SYSTEM=true BUNDLE_FROZEN=true BUNDLE_GEMFILE="$PWD/bench/projects/Gemfile" \
  bundle install --prefer-local
out=$(mktemp -d)
ruby --disable-gems bench/harnesses/projects.rb ./hgb "$out/results"
```

- **Savings** runs the pure Ruby calculator under CRuby, native hgb (AOT) and the Blood interpreter. **Shipping** exercises the gem-free Rack interface with 100 calls under CRuby and Blood.
- **Rack, Hanami, Sinatra and Rails** run small [deposit quote applications](projects/) on the real gems. Each receives the same five GETs via `Rack::MockRequest`: two terms, a rounding boundary, an invalid term and a missing route. Rails uses `Rails::Application` and Action Controller without a database. No network server is involved.
- **Blood** attempts each original entry without Ruby. **Hybrid** keeps the entire framework on CRuby and replaces only the [interest calculation](projects/deposit.rb) with an hgb shared library via Fiddle. A hybrid match does not mean hgb can boot the framework.
- **Profiled** trains on Rack, Sinatra and Hanami separately and builds release executables with native application handlers, helpers and eligible framework methods. Remaining code runs in the Blood interpreter. Each launch must match CRuby and enter the native route, `quote` and `maturity` workers as often as observed in training. The harness also checks `[]` on Sinatra and Hanami parameters and Sinatra’s `convert_key`. `native_calls` includes the five initial requests. Rack handles its own 404; Sinatra and Hanami skip the route on a miss. Invalid terms enter `quote` but skip `maturity`. Training and compilation are excluded. Keep the output private: profiles include Ruby source.

`summary.json` records versions, commands, streams, exit/signal, compile and runtime failures, mismatches and raw nanosecond samples. Only successful byte-for-byte matches to CRuby are paired. Each launch is checked again; changing output invalidates the timing. Shipping, Rack, Sinatra and Hanami must pass on Blood. Other Blood-only exit-1 diagnostics are compatibility gaps. A failed reference, build, required run, crash or output difference fails the run.

Each profiled sample also records `native_versions` for every worker entered during the launch. Join these counts to `definitions[].version` in the corresponding project profile to see which middleware and dispatch methods actually ran natively.

The Blood Rack run interprets the original application and driver. It loads Rack 3.2.9's Ruby classes and uses native Blood paths for common mock GETs, request parameters, headers and response buffering when the installed sources match the supported revision. It also supplies the Rack utility/query-parser subset and the required URI, StringIO and time operations. Tracing and profiling keep the Ruby method bodies. This checks in-process GETs, not arbitrary middleware, uploads, cookies or HTTP serving. Each launch includes all 105 requests. The Blood timings are **not** for an AOT-compiled application.

The Blood Sinatra run uses the same Rack path and the unchanged app. Its **test-only** adapter interprets selected Sinatra 4.2.2 methods from the installed gem, including `get`, `call!`, `invoke`, `halt` and `Response#finish`. Blood supplies boot, route registration and dispatch, literal and named path matching, and a subset of response helpers and middleware behavior. Timings include this smaller boot, not the complete Sinatra stack. No server, templates, sessions or full Rack::Protection stack.

The Blood Hanami run loads the app, routes and actions from the project directory. It executes Hanami 3.1.0's `boot` and `setup` entry files and selected gem methods, including `Slice.call`, `Router#call`, `Action#call` and `Action#finish`. The test adapter replaces container setup, component discovery, route lookup, default configuration and parts of parameter and response handling. This is not full Zeitwerk, middleware, provider or slice support.

Launch medians include startup and output capture but exclude compilation. Ruby/hgb above 1 favors hgb. **Requests/s** is the median batch rate using the monotonic clock inside each engine: five initial GETs before timing, then 100 sequential `Rack::MockRequest` calls including response checks. This measures neither network traffic nor concurrent load. `summary.json` also records µs/request and raw batch durations. Order rotates each round. Defaults: three warmups and 15 measured launches per engine. For a quick smoke run only, prefix the last command with `HGB_PROJECT_WARMUPS=0 HGB_PROJECT_RUNS=1`.

## Ruby applications

With CRuby 4, Blood and Hyperfine 2 on `PATH`, choose a fresh directory and run from the repository root:

```sh
out=$(mktemp -d)
ruby --disable-gems bench/harnesses/applications.rb ./hgb "$out/apps"
```

The [examples](../examples/README.md#applications) include two native executables and one interpreted Rack service. The runner builds once and checks both streams and exit success against CRuby before timing anything. It measures a 30-year savings projection, a generated 10,000-record latency log and 100 `APP.call` requests per Rack process. No HTTP, Rack gem or server startup is involved. Results include process startup and output to the null device. Each JSON file retains 15 timed runs after three warmups, including peak resident memory.

Commands and methodology are documented in [Performance](../docs/performance.md) and [Benchmarks guide](../docs/guides/benchmarks.md). Use `test/run.sh --targets` for the manual target checks.
