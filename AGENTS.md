# hgb contributor and agent guide

Short map for working in this repository. Full details live in [docs/architecture.md](docs/architecture.md), [docs/development.md](docs/development.md), and [docs/testing.md](docs/testing.md).

## Goals and constraints

- hgb is an **experimental Ruby AOT compiler** written in Blood. Lead with native compilation, then explain how the same compiler helps developers find bugs. Describe the supported subset, not arbitrary Ruby or Rails compatibility.
- Put compiler analyses in `hgb` first. Expose CLI commands and share structured results with the native viewer and browser. Preserve file, method, revision and location; don't parse a human report or infer semantics in JavaScript. Keep demos editable and lead with a consequence, not a node count.
- Separate evidence: aliases are not ownership proofs; possible effects are not traces; no static caller in a file does not mean safe to delete. Explain guards and assumptions. `--semantic-diff` never runs Ruby and equal facts don't prove equivalence. `--diff` executes both sides.
- Explain which work the optimizer removes and why a rewrite is safe. Verify output against CRuby before timing. Pass counts are not speedups; keep measured results tied to their corpus, toolchain and host.

## Layout

- `src/` — one Blood package (`hgb`), one namespace (`hgb`), stage folders. The large parser/emitter/inference/evaluate modules are split across sibling files and expose package-visible `parser_*`/`emitter_*`/`inference_*` free helpers because `T.method` definitions are file-local.
  `syntax/` (lexer/parser), `check/` (inference/analyses), `passes/` (optimizations), `runtime/` (interpreter/runtime), `emit/` (codegen), `verify/` (models and Rails checks), `profile/` (profile runtime builds), `drive/` (CLI modes). `src/main.blood` is the CLI entry.
- `viewer/` — independent Blood package; may depend on `hgb`, never the reverse.
- `tools/web/` — Blood/WASI adapter for `site/`. Keep fresh instances for static checks, stateful hirb isolated, and worker limits intact. Change worker and WASM cache versions together when the protocol changes.
- `host/rails/` — Ruby/JRuby/C host bridge; located through `HGB_RAILS_FRONTEND` or the `host/rails/` fallback.
- `test/` — grouped CRuby differential tests (`language/`, `runtime/`, `optimizations/`, `rails/`, `projects/`, `targets/`), opt-in `external/`, shell harnesses in `scripts/`.
- `bench/` — `programs/` (Ruby inputs), `harnesses/` (Ruby/JS runners), `targets.mjs`.
- `examples/` — small Ruby compiler inputs; smoke-tested by `tools/check.sh`.
- `tools/` — `check.sh` (shared gate) and `video/` renderer.
- `docs/` — current docs, guides, plans, history. Keep `README.md` user-facing and short.
- `LICENSE`, `SECURITY.md`, `.github/workflows/ci.yml` — release metadata, trust model, and SHA-pinned CI.
- `pkg/` — generated SDK copy from `flake.nix`; gitignored, never edit or commit.

## Commands

```sh
nix develop
blood test src/
blood check src/ viewer/ tools/web/
blood lint --dead --entry hgb.main --entry viewer.main --entry web.main src/ viewer/ tools/web/
blood build hgb.main -o hgb
bash tools/check.sh
bash test/run.sh ./hgb
```

`tools/check.sh` is the single gate shared by local development, `nix flake check`, and CI. It runs Blood check/lint, `tools/coverage.sh` (Blood unit tests in debug native, release+guard, and VM lanes plus `test/run.sh`), examples smoke tests, and `--diff` checks. `test/run.sh --external` runs opt-in external tests when their env/fixtures are set; `--targets` runs manual WASM/cdylib checks. `HGB_SANITIZERS=1` enables local ASan/UBSan/TSan lanes outside Nix.

## Rules and traps

- For a Blood upgrade, check the latest stable upstream release and `blood --version` inside `nix develop`. A stale `BLOOD_TOOLCHAIN` can override the binary. Pin `workspace.blood`, all host checksums and the matching SDK in `flake.nix` together. Move stale generated `pkg/` aside and re-enter the shell; never patch SDK files.
- Check visibility with `blood test src/drive/visibility_tests.blood` and `ruby test/language/visibility.rb ./hgb` using a fresh binary. On macOS run `blood test viewer/` and render `hgb-viewer --stage diff --png build/review.png`. For web, `nix build .#web-demo --out-link site/wasm`, serve `site/` over HTTP and exercise edits, diagnostics and revision selection on desktop and mobile. Don't rely on a screenshot of a preset.
- Run dead-code analysis with all three entry points above. Check generated calls, profile sources and tests before removing a definition.

- Keep files in `namespace hgb`; do not add nested `package.blood` files under `src/` without a deliberate public API boundary.
- Blood unit tests are sibling `*_tests.blood` files; `blood test` discovers them by filename.
- New logic needs coverage: Blood unit test for pure model/helper code and a CRuby differential case for user-visible compiler/runtime behavior.
- When moving runtime, parser, inference, or pass sources, update the explicit allowlist in `src/profile/profile_build.blood` (`HGB_RUNTIME_SRC`).
- When moving `host/rails/` files, update `flake.nix`, `src/drive/rails.blood`, `src/drive/project.blood`, `src/emit/host.blood`, and `test/external/` relative paths together.
- Never commit build outputs (`build/`, `target/`, `pkg/`, `hgb`, `fib`, `result*`, `*.wasm`, `*.dylib`, `*.so`).
- `--diff`, replay tests, external tests, and benchmarks execute trusted code on both sides; document that requirement and use fresh/private output directories.
- Keep numeric checks explicit (overflow/div-by-zero), never silently ignore unsupported Ruby constructs, and never add a Ruby fallback to Blood-only execution paths.
- Do not widen profile runtime trust beyond the explicit allowlist.

## Documentation

- User-facing overview: `README.md`.
- Current architecture/development/testing/performance: `docs/`.
- Guides: `docs/guides/`.
- Roadmaps: `docs/plans/`.
- Immutable historical measurements: `docs/history/` (preserve old paths in historical text).
- `docs/README.md` is the index; keep status labels accurate.
