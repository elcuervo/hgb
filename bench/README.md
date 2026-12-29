# Benchmarks

- `programs/` — Ruby inputs compiled by hgb: `arrays.rb`, `loop.rb`, `puts.rb`.
- `harnesses/` — runners: `spinel.rb` (output coverage and paired benchmarking), `rubyspec.rb` (RubySpec differential adapter), `rails_batch.rb` (native batch timing inside a Rails host).
- `targets.mjs` — WASM/cdylib build, startup, and call measurements.

Rules:

- Only run trusted programs; `--diff`/harnesses execute code on your machine.
- Keep generated reports and executables under ignored `build/` directories or fresh temporary paths; never commit outputs.
- Compare against CRuby 4 on identical input, check output/exit before timing, and report raw medians with warmups/sample counts.

Commands and methodology are documented in [Performance](../docs/performance.md) and [Benchmarks guide](../docs/guides/benchmarks.md). Use `test/run.sh --targets` for the manual target checks.
