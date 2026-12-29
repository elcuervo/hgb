# hgb

[Repository](https://github.com/elcuervo/hgb) · [Documentation](docs/README.md) · [MIT License](LICENSE)

hgb is a small ahead-of-time Ruby compiler written in [Blood](https://github.com/anomalyco/blood). It parses Ruby, infers one concrete signature per method, emits Blood source, and uses `blood build` to produce a standalone native executable. Normal compilation and native execution do not require Ruby.

Status: active development. The AOT subset is tested against CRuby with differential tests; Rails support ranges from hybrid CRuby/JRuby hosts to an experimental, incomplete Blood-only interpreter. See [docs/README.md](docs/README.md) for the full documentation index and limits.

## Try it

```sh
nix run . -- examples/fib.rb -o fib
./fib
```

This prints `0`, `1`, `55` and `6765` on separate lines. To inspect the generated Blood instead of building an executable, omit `-o`:

```sh
nix run . -- examples/fib.rb
```

`hgb FILE.rb -o PATH` builds in a temporary Blood package, separate from the project. Without `-o`, stdout contains only the generated source. Syntax and type errors go to stderr with the Ruby line and byte column.

Native builds reuse a finished executable when the generated Blood, build flags, and toolchain match. This also applies to `run` and `--diff`; project linking, type checks, and comparisons still run. First builds use full release optimization and LTO. Set `HGB_CACHE=0` to force a fresh build, or delete `${XDG_CACHE_HOME:-$HOME/.cache}/hgb` to clear the cache. Use a private cache directory: entries contain compiled program data.

## What it supports

- Signed 64-bit integer and Float arithmetic, nullable values, fixed-layout classes, structs, tagged unions/visitors, arrays, hashes, strings, files, threads, interpolation, CLI arguments, and more. See [Ruby subset](docs/ruby-subset.md).
- Optimization passes with inspection, pass isolation, and CRuby diffing. See [Optimization workflow](docs/guides/optimizations.md).
- WASI, WebAssembly modules, `cdylib` libraries, and C/JavaScript bindings. See [Targets](docs/guides/targets.md).
- `hgb run` for linking Ruby projects and `hgb rails` for hybrid CRuby/JRuby hosts, a Blood-only interpreter, Rack probes, worker checks, lifecycle verification, and profile-built native workers. See [Ruby projects](docs/guides/ruby-projects.md) and [Rails](docs/guides/rails.md).
- Type comments (`#:`) and `--check` / `--inspect`. See [Compiler inspection](docs/guides/compiler-inspection.md).
- Differential testing against CRuby and RubySpec, plus benchmarks. See [Testing](docs/testing.md), [Differential testing](docs/guides/differential-testing.md), and [Benchmarks](docs/guides/benchmarks.md).

## Repository tour

```text
src/        Blood compiler stages (one hgb package, namespace hgb)
viewer/     Native compiler viewer (separate Blood package)
host/       Ruby/JRuby/C host bridge (host/rails/)
test/       Grouped CRuby differential tests and shell harnesses
bench/      Benchmark programs and harnesses
examples/   Small Ruby compiler inputs
tools/      Shared check gate and demo video renderer
docs/       Architecture, development, testing, guides, plans, and history
flake.nix   Pinned Blood toolchain and reproducible builds
```

See [Architecture](docs/architecture.md) and [Development](docs/development.md) for details. `nix develop` populates the ignored `pkg/` directory from the pinned Blood SDK; no global install or separate package fetch is needed.

## Develop and verify

```sh
nix develop
blood test src/
blood check src/ viewer/
blood lint src/ viewer/
blood build hgb.main -o hgb
bash tools/check.sh
```

`nix flake check` runs the same shared check gate through `tools/check.sh`: Blood unit tests, type checking, linting, grouped Ruby differential tests, shell harnesses, examples smoke checks, and compiler inspection checks. CI runs it on Linux and macOS.

## Docs

- [Architecture](docs/architecture.md) — compiler pipeline, module folders, runtime modes, invariants
- [Development](docs/development.md) — Nix shell, builds, environment variables, ignored paths
- [Testing](docs/testing.md) — unit, differential, external tests and coverage expectations
- [Performance](docs/performance.md) — benchmark method and current results
- [Ruby subset](docs/ruby-subset.md) — supported Ruby constructs
- [Guides](docs/README.md) — optimization, targets, projects, Rails, inspection, diffing, benchmarks, demo video
- [Rails verification plan](docs/plans/rails-verification.md) — verification roadmap and limits
- [Organization plan](docs/plans/organization.md) — repository layout plan
- [Optimization history](docs/history/optimizations.md) — historical experiments and measurements

See the [Blood guide](https://github.com/anomalyco/blood/blob/v0.0.25/skills/blood/SKILL.md) or `blood guide` for language help.

## License and security

hgb is distributed under the [MIT License](LICENSE). See [SECURITY.md](SECURITY.md) for the trust model and vulnerability reporting.
