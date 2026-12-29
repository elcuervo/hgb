# Development

The Nix flake pins Blood 0.0.25, its standard library and matching package sources for Apple Silicon macOS and x86-64 or arm64 Linux.

## Enter the development shell

Run `nix develop` from the repository root. It populates the ignored `pkg/` directory for `workspace.blood`; no global install or separate package fetch is needed. If the SDK changes, move `pkg/` aside and re-enter the shell.

```sh
nix develop
blood test
blood check
blood lint
blood build hgb.main -o hgb
./hgb examples/fib.rb -o fib
./fib
```

`nix build` packages the compiler with its Blood toolchain. `nix flake check` runs the Blood checks, differential tests, and native output checks through `tools/check.sh`.

## Direct commands

Without entering the Nix shell, ensure `pkg/` matches the pinned SDK and use a Blood 0.0.25 toolchain on `PATH`. The repository's `tools/check.sh` runs the full gate (Blood unit tests, type check, lint, grouped Ruby differential tests, shell harnesses, examples smoke checks and compiler inspection checks).

```sh
blood test src/
blood check src/ viewer/
blood lint src/ viewer/
bash tools/check.sh
bash test/run.sh ./hgb
```

When building `hgb` for tests, compile to a local executable or use the Nix-built binary:

```sh
blood build hgb.main -o hgb
```

## Environment variables

| Variable | Purpose |
| --- | --- |
| `HGB_RUNTIME_SRC` | Source directory for runtime allowlisted files used by profile-built executables. Defaults to `src` in the Nix shell/wrapper and `test/scripts/profile.sh`. |
| `HGB_RAILS_FRONTEND` | Path to `host/rails/extract.rb`; set by the Nix shell/wrapper. |
| `HGB_RAILS_RUBY` | Ruby executable for host scripts; defaults to `ruby`. |
| `HGB_CACHE` | Set to `0` to disable reuse of finished native builds. |
| `XDG_CACHE_HOME` | Controls the default `hgb` cache location. Use a private cache; entries contain compiled program data. |
| `BLOOD_CC`, `BLOOD_WASM_LD` | Compiler and linker used for WASM/library targets outside Nix. |
| `HGB_APP_RUBY`, `HGB_JRUBY` | Engine executables for hybrid Rails hosts. |

## Generated and ignored paths

- `pkg/` — SDK packages copied from the pinned Blood source (gitignored).
- `build/`, `target/`, `.blood/` — local build/compiler state (gitignored).
- `hgb`, `hgb-viewer`, `fib`, `result*`, `rubyspec_temp/` — local build outputs and temporary reports (gitignored).
- `*.dylib`, `*.so`, `*.wasm`, ABI JSON/headers — generated target outputs; keep them under ignored paths.

## Reference

See the [Blood guide](https://github.com/anomalyco/blood/blob/v0.0.25/skills/blood/SKILL.md) or `blood guide` for language help. Contracts live in `docs/architecture.md`, `docs/testing.md`, and `AGENTS.md`.
