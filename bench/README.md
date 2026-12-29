# Benchmarks

- `programs/` — Ruby inputs compiled by hgb: `arrays.rb`, `loop.rb`, `puts.rb`.
- `harnesses/` — runners: `spinel.rb` (output coverage and paired benchmarking), `rubyspec.rb` (RubySpec differential adapter), `rails_batch.rb` (native batch timing inside a Rails host).
- `targets.mjs` — WASM/cdylib build, startup, and call measurements.

Rules:

- Only run trusted programs; `--diff`/harnesses execute code on your machine.
- Keep generated reports and executables under ignored `build/` directories or fresh temporary paths; never commit outputs.
- Compare against CRuby 4 on identical input, check output/exit before timing, and report raw medians with warmups/sample counts.

With Hyperfine 2, a successful paired `spinel.rb` run writes `native.csv` in the output directory, one row per requested program. For both executables it records median launch time (ms), file size (bytes), and median peak resident memory (bytes) from the same 15 timed launches after 3 warmups. Failed pairs prevent export. Hyperfine 1.x still produces timing results without a CSV.

To regenerate the CSV without executing any programs, keep `summary.json`, each case's `hyperfine.json`, and both original binaries together and run `ruby --disable-gems bench/harnesses/spinel.rb --export build/results`.

## Ruby applications

With CRuby 4, Blood and Hyperfine 2 on `PATH`, choose a fresh directory and run from the repository root:

```sh
out=$(mktemp -d)
ruby --disable-gems bench/harnesses/applications.rb ./hgb "$out/apps"
```

The [examples](../examples/README.md#applications) include two native executables and one interpreted Rack service. The runner builds once and checks both streams and exit success against CRuby before timing anything. It measures a 30-year savings projection, a generated 10,000-record latency log and 100 `APP.call` requests per Rack process. No HTTP, Rack gem or server startup is involved. Results include process startup and output to the null device. Each JSON file retains 15 timed runs after three warmups, including peak resident memory.

Commands and methodology are documented in [Performance](../docs/performance.md) and [Benchmarks guide](../docs/guides/benchmarks.md). Use `test/run.sh --targets` for the manual target checks.
