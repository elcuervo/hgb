# Testing

The test suite has two layers: Blood unit tests discovered by the Blood toolchain, and Ruby differential tests that compare hgb's native output with CRuby.

## Blood unit tests

Tests live beside their subject as `*_tests.blood` files under `src/` (for example `src/emit/compiler_tests.blood` and `src/verify/model_tests.blood`). Run them with:

```sh
blood test src/
```

On macOS the viewer tests are included by CI and the Nix check (`blood test src/ viewer/`). Tests use sentence-style names. Keep each test deterministic, isolated, and focused on observable behavior or model invariants.

## Differential tests

Default Ruby tests live under `test/<group>/`. They compare hgb with CRuby (`ruby --disable-gems`) or exercise offline verification and CLI diagnostics.

```sh
ruby --disable-gems test/language/syntax.rb ./hgb
```

Run the default suite through the single runner:

```sh
bash test/run.sh ./hgb
# or inside Nix
bash test/run.sh "$(type -P hgb)"
```

`test/run.sh` runs the same Ruby tests and three shell harnesses as the Nix check. Set `HGB_PARALLEL=1` to run independent differential groups in three lanes, as in Nix. Single-group runs are unchanged. Useful modes:

- `--group language` (or `runtime`, `optimizations`, `rails`, `projects`, `targets`) runs one group.
- `--external` runs `test/external/chatwoot.rb`, `chatwoot_imports.rb`, and `rails_boot.rb`; these require generated/pinned Rails fixtures or full engines and are intentionally outside the default gate.
- `--targets` runs `test/scripts/targets.sh`, which additionally requires a wasm-capable Clang/wasm-ld, Node, and Ruby.

Shell harnesses in `test/scripts/`:

- `profile.sh` — profile-built runtime workers; depends on `HGB_RUNTIME_SRC`.
- `blood_boot.sh` — optional Blood-only Rails fixture boot checks.
- `optimizations.sh` — pass combinations and generated Blood stability.
- `targets.sh` — manual WASI/WebAssembly/cdylib checks.

## Full local gate

```sh
bash tools/check.sh
```

The script runs `blood check`, `blood lint`, `tools/coverage.sh` (Blood unit tests in debug native, release+guard, and VM lanes, then `test/run.sh`), example smoke checks, and `--diff` comparisons. `flake.nix` and CI call this script so local and CI checks stay aligned. Run `bash tools/coverage.sh ./hgb` directly to exercise the coverage lanes without the rest of the gate. Set `HGB_SANITIZERS=1` outside Nix to add ASan, UBSan, and TSan unit-test lanes; the Nix cc-wrapper target setup hangs sanitizer tests, so CI skips them.

## External tests

- `test/external/chatwoot.rb` and `test/external/chatwoot_imports.rb` require a trusted pinned Chatwoot checkout and installed gems; see [Rails verification plan](plans/rails-verification.md).
- `test/external/rails_boot.rb` generates an isolated Rails 8.1 app and compares hybrid CRuby/JRuby hosts with ordinary `bin/rails`; install the documented gems before running.
- RubySpec and Spinel harnesses are documented in [Differential testing](guides/differential-testing.md) and [Benchmarks](guides/benchmarks.md).
- The [project testbed](../bench/README.md#project-compatibility-and-speed) compares pure Ruby, Rack, Hanami, Sinatra and Rails with CRuby 4, separating whole-program execution from native services hosted by Ruby.

Only run `--diff`, replay tests, and external tests on trusted programs: both sides execute code on your machine.

## Coverage expectations

- Every compiler source file should be reachable from at least one Blood unit test, differential test, or CLI smoke check; `tools/check.sh` covers the documented pipeline.
- New features need a CRuby differential case (normal, boundary, and unsupported/error inputs where applicable) plus a Blood unit test when they add a model or pure helper.
- New modules should land with a sibling `*_tests.blood` file when they introduce pure logic.
- Linux and macOS CI run `tools/check.sh` in three parallel jobs: `compiler` (check, lint, unit tests and examples), `native` (language, runtime and optimizations), and `integration` (Rails, projects, render and shell tests). Run without an argument for all three. `HGB_PARALLEL=1` also runs the three native groups concurrently.
- Test CI uses Ruby 4.0.10 and the pinned Blood distribution and SDK directly, without Nix. `tools/ci-blood.sh` verifies both downloads on a cache miss. Update its platform and SDK pins together with `workspace.blood` and `flake.nix`. The jobs share the toolchain cache per platform and restore Blood object files per toolchain, Clang and job. They rebuild hgb and run the checks on every push affecting code.
