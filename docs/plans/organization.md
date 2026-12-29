# hgb repository organization plan

Status: completed — implemented across the repository layout, docs, tests, host bridge, coverage lanes, CI, and release metadata. The mapping tables below describe the pre-reorganization sources and target layout; see the final section for implementation notes.

Scope: top-level layout, Blood package/workspace boundaries, `src/` module folders, host code, tests, benchmarks, examples, docs, tooling, CI, and build-artifact hygiene. This plan does not change compiler behavior or add features.

## 1. Research basis

Forty parallel research agents inspected the Blood ecosystem:

- 10 deep-dive slices of [`anomalyco/blood`](https://github.com/anomalyco/blood) (~20.0k stars, `dev`): top-level layout, package/workspace manifests, compiler stage layout, compiler modularity, test discovery and placement, package boundaries, docs and agent docs, CI/release tooling, apps/tools, benchmarks, examples/editors/site.
- 30 slices covering the highest-starred and curated Blood repositories found through GitHub topic/code search (`blood-lang`, `blood`, `package.blood`, verified against the repository trees). Highlights: `context-dot-dev/blood-browser` (4.3k), `erkamyaman/blood-native` (521), `samueljcook/vorma` (501), `danielwh2/dormer` (483), `Heman10x-NGU/llama.blood` (265), `0xkernveil/BloodDB` (148), `Dafenxz0/blooddesk` (145), `vixhal-baraiya/microgpt-blood` (139), `saboorsarem/Blood-Office` (124), `G-man3207/Hemoglobin` (124), `butttons/dora` (115), `hashgraph-online/blood-scanner` (110), `Porabuild/PoraUI` (109), `orhun/batatui` (108), `yvescomputer/v8-blood` (92), `ilyasakin/bloodpdf` (91), `BenGFly/retina` (88), `tuancookiez-hub/bone-native` (87), `ribelo/skybleed` (83), `erik-kroon/bloodstream` (69), `robzilla1738/blood-transfusion` (56), `robzilla1738/blood-computer-use` (50), `baronunread/blood-oath` (39), `rastreus/bloodkit` (38), `tuancookiez-hub/bloodyframes` (35), `grisetio/blood-nix` (35), `ryuzcorp/blade` (30), plus `selvan/bloodmoon`, `johnnymakhoul/sang`, `ryuzcorp/bless`, `hashgraph-online/awesome-blood`, `neiii/awesome-blood`, `ExtraBinoss/awesome-blood`, `tryalan-ai/bpip`, `mattmartinez/Murmur`, `fahmiirsyadk/devour`, `peterpme/blood-messages`, `vinibarbosabr/bloog`, and `c17r/blood-spatter` via the hyper-blood task.
- Direct inspection of hgb's own sources, manifests, flake check, tests, and generated/ignored paths.

Verification notes from the research:

- `morluto/rea` (514k stars, tagged `blood`) is **not** a Blood project: zero `.blood` files, TypeScript codebase.
- `samueljcook/vorma` currently publishes only a README; the Blood rewrite is private. Its historical public tree was a Rust/TypeScript monorepo.
- `danielwh2/dormer` is a mixed Rust/C/ObjC project with a real 32-file Blood workspace layer.
- `anomalyco/blood` is the only repository with a mature, large-scale Blood compiler/package layout; the rest are smaller examples of the same conventions.

### Correction to agent assumptions

Several agents assumed `src/affine.blood`, `dense_sweep.blood`, `rectangular.blood`, `sparse.blood`, `scalar_updates.blood`, `xor_stride.blood`, `modular_fold.blood`, etc. were benchmark or experiment kernels and suggested moving them to `bench/`. Source inspection shows they are **compiler optimization passes and codegen support** (`Program`/`Emitter` analysis and emission) used by `compiler.blood`. They stay in the compiler package under `src/passes/` and `src/emit/`; only the actual `bench/*.rb` harnesses live in `bench/`.

## 2. What the ecosystem converges on

| Principle | Evidence in Blood repos | Decision for hgb |
| --- | --- | --- |
| One package/namespace per cohesive unit; folders organize stages, not packages | `anomalyco/blood` compiler has one manifest and stage folders (`syntax/`, `check/`, `own/`, `emit/`, ...); `bloodmoon`, `v8-blood`, `bless` use one package for the engine and folders per stage | Keep one `hgb` package and `namespace hgb`; move files into stage folders without adding `package.blood` or changing namespaces |
| Split packages only at real capability/FFI/host boundaries | `anomalyco/blood` leaf packages at FFI/optional-dep walls; `BloodDB`, `BloodDesk`, `llama.blood`, `BloodOffice` isolate pure core from host/FFI/platform packages | Do not split `src/` into multiple packages in v1. Keep `viewer/` as a separate package; isolate Ruby/C host code in `host/rails/` |
| Pure core declares `caps: []`; entry points declare capabilities; tests use `test_caps`/`test_deps` | `bloodpdf`, `bloodbrowser`, `PoraUI`, `BloodDesk`, `oath`, `bloodstream` | Keep capabilities in the root manifest when audited; use `test_deps` for test-only `verify` needs later |
| Blood unit tests are co-located as sibling `*_tests.blood`; `blood test` discovers them automatically | `anomalyco/blood` infers `[.Test, .Leaf]` batches from filenames; `bloodpdf`, `Hemoglobin`, `bless`, `Dora`, `Murmur` co-locate tests | Keep `compiler_tests.blood`, `model_tests.blood`, `array_model_tests.blood` beside their subjects; add new unit tests beside extracted modules |
| External/differential tests live apart from Blood unit tests, with a single runner | `BloodDB` (`tests/` + binary env var), `BloodBrowser` (`tests/<area>/run`), `Murmur` (`tools/check.sh`), `Bloodstream` (`scripts/check`), `Retina` (`.github/checks.sh`) | Keep CRuby differential `.rb` tests under `test/`, grouped by subsystem, with `test/run.sh` as the single runner |
| Repo scripts live in `tools/` or `scripts/`, not mixed into `test/` or root | `anomalyco/blood` `tools/` + `apps/bdev`; `Murmur` `tools/check.sh`; `Bloodstream` `scripts/`; `tryalan-ai/bpip` `bench/` + `notes/`; `Dora` inline scripts | Put the shared check gate in `tools/check.sh`; keep test harnesses in `test/scripts/`; put video renderer in `tools/video/` |
| Top-level product/user examples are separate from tests and are smoke-tested | `anomalyco/blood` `examples/` + `skills/blood/examples/` + doc examples package; `blood-browser` examples separated | Keep `examples/*.rb` as compiler inputs; add `examples/README.md` and smoke-test them in the check script |
| Benchmarks are registered and documented, never mixed into product source | `anomalyco/blood` `bench/README.md` + manifest; `blood-browser` `bench/`; `llama.blood` `bench/` | Add `bench/README.md`, group programs/harnesses, keep results under ignored `build/` |
| Docs are split by role and status; historical logs do not stay as giant root files | `anomalyco/blood` `docs/README.md` index, `docs/style.md`, `docs/invariants.md`, `docs/compiler-workflow.md`, no root plan; `BloodDB` ADRs; `oath` docs package | Create `docs/` with index and status headers; move `PLAN.md` and `OPTIMIZATION_PLAN.md` into `docs/`; slim root `README.md`; add `AGENTS.md` |
| Generated/vendored content is explicit and ignored or marked, never mixed with first-party packages | `BloodyFrames` `tools/` generators; `Retina` generated headers marked + regenerator; `Dormer` hygiene script; most repos ignore binaries/build/`target/` | Keep `pkg/` as the flake-provided SDK copy (never first-party code); keep `build/`, `target/`, binaries, `result*`, `rubyspec_temp/`, `.DS_Store`, `.ruby-lsp/` ignored |
| One check command is shared by local dev, Nix checks, and CI; toolchain pinned | `Murmur` `tools/check.sh`; `Bloodstream` `scripts/check`; `Retina` `.github/checks.sh`; `blood-scanner`/`Dora` pinned installs | Extract flake's inline check list into `tools/check.sh` + `test/run.sh`; both flake and CI call it; keep Blood 0.0.25 pinned |

Deliberately **not** copied in v1: `anomalyco/blood`'s multi-thousand-file monorepo structure, `site/`, `editors/`, `skills/`, `releases/`, `apps/bdev`, per-package `package.blood` splits, and `blood-nix`/lockfile migration. Those are premature for a 77-file compiler and are recorded as deferred work.

## 3. Hard constraints in the current hgb tree

These must be handled by any move:

1. **One namespace, cross-file private access.** All 77 `src/*.blood` files declare `namespace hgb`; there are ~952 `priv` declarations and private-field construction/access across files. Blood subfolders without a `package.blood` keep the parent namespace, so moving files into `src/<stage>/` preserves lookup. Do **not** add `package.blood` under `src/` subfolders or rename namespaces (`hgb.syntax`, etc.) in this plan; that would force public API conversion.
2. **`priv fn Type.method` is file-local.** Shared `Parser.*` and `Emitter.*` methods currently rely on being in the same file. Before splitting `parser.blood` (2,697 lines) or `compiler.blood` (2,600 lines), convert cross-file shared helpers to free `priv fn`s in `namespace hgb` (the pattern used by `anomalyco/blood` for shared cursor/emitter logic), or keep a facade file that holds the shared methods.
3. **Profile builds use a hardcoded runtime allowlist.** `src/profile_build.blood` reads `HGB_RUNTIME_SRC` (set to `src` in `flake.nix` and defaulted in `test/profile.sh`) and copies exactly these 18 basenames into a temporary flat package before `blood build`: `lexer`, `parser`, `format`, `infer`, `round`, `poly`, `fold`, `runtime`, `evaluate`, `blocks`, `features`, `profile`, `rack`, `runtime_loop`, `runtime_reduce`, `affine_math`, `series_math`, `recurrence`. When those files move into stage folders, update this list to source relative paths while still writing flat destination names into the temporary package. `profile_emit` stays compiled into hgb itself.
4. **Rails host paths are wired through env, flake, and source fallback.** `rails/` is referenced by:
   - `flake.nix` shellHook `HGB_RAILS_FRONTEND="$PWD/rails/extract.rb"`,
   - `flake.nix` wrapper `--set HGB_RAILS_FRONTEND ${./rails}/extract.rb`,
   - `flake.nix` check `test/rails.rb ... ${./rails}/replay.rb`,
   - `src/rails.blood` fallback `.Some(std.path.join(dir, "rails/$name"))` and messages,
   - `src/host.blood` message `hgb rails: cannot locate rails/host.rb`,
   - `src/project.blood` message `set HGB_RAILS_FRONTEND to rails/extract.rb`,
   - `test/chatwoot.rb` / `test/chatwoot_imports.rb` (`require_relative '../rails/replay'`, root `hgb` path),
   - `PLAN.md` and README references.
   Move `rails/` only with all of these updated in the same change.
5. **`pkg/` is a generated SDK copy, not project source.** `.gitignore` ignores `/pkg/`; `flake.nix` copies Blood 0.0.25's `pkg/{abi,color,gpu,motion,verify,ui}` there (with `.hgb-sdk` stamp) and `workspace.blood` lists those members. Do not add hgb code under `pkg/`. Keep this mechanism untouched in v1; migration to `package.lock`/`blood pkg fetch`/`blood-nix` is a deferred, separately verified phase.
6. **`viewer/` is an independent workspace package.** It has its own `package.blood` (`name: "viewer"`, `entry: "viewer.main"`, deps `hgb`, `ui`, `ui.app`) and files (`main.blood`, `graph.blood`, `lab.blood`, `visual_tests.blood`, `export.blood`). Keep it outside `src/` and never let hgb core depend on it.
7. **Flake check embeds ~50 test invocations.** `flake.nix` lines ~127–260 run `blood test/check/lint src/ viewer/`, 48 default Ruby differential tests, three shell harnesses (`profile.sh`, `blood_boot.sh`, `optimizations.sh`), example smoke checks, and `--diff` checks. Moving tests/scripts requires extracting that list into `test/run.sh` or keeping flake in sync. `chatwoot.rb`, `chatwoot_imports.rb`, and `rails_boot.rb` are opt-in and intentionally not in the flake gate; `targets.sh` is manual because it needs wasm-capable clang/wasm-ld, Node, and Ruby.
8. **`blood test src/`, `blood check src/ viewer/`, `blood lint src/ viewer/` recurse.** Moving source files into subfolders does not require manifest `batches:` changes; test file names ending `_tests.blood` are auto-discovered.
9. **`test/sort.rb` defaults to `../bench/spinel.rb`**; moving either file requires updating its default. `test/chatwoot*.rb` assume repo-root `hgb` and `../rails/replay`; update their relative paths when tests move.

## 4. Target repository layout (v1)

```text
hgb/
├── README.md                     # slim overview, quickstart, repo map, docs links
├── AGENTS.md                     # short contributor/agent guide (layout, commands, constraints)
├── package.blood                 # hgb package: src "src", entry hgb.main
├── workspace.blood               # unchanged in v1 (".", "viewer", "pkg/...")
├── flake.nix / flake.lock        # pinned Blood 0.0.25; check delegates to tools/check.sh
├── .gitignore / .gitattributes
├── .github/                      # Phase 5: thin CI + optional PR template/CODEOWNERS
├── docs/
│   ├── README.md                 # index with Status labels
│   ├── architecture.md           # pipeline, module map, runtime modes, invariants
│   ├── development.md            # nix develop, build, pkg/ generation, env vars
│   ├── testing.md                # Blood unit tests, differential suite, external tests
│   ├── performance.md            # durable benchmark methodology and current results
│   ├── guides/                   # user-facing usage moved out of README
│   ├── plans/
│   │   ├── rails-verification.md # from PLAN.md
│   │   └── organization.md       # from ORGANIZATION_PLAN.md after implementation
│   └── history/
│       └── optimizations.md      # verbatim OPTIMIZATION_PLAN.md (Status: historical)
├── src/                          # one package, one namespace hgb; stage folders only
│   ├── README.md                 # pipeline/module map
│   ├── main.blood                # CLI entry (stays at src root)
│   ├── syntax/                   # lexer, parser
│   ├── check/                    # type inference and analyses
│   ├── passes/                   # optimization passes
│   ├── runtime/                  # evaluator, runtime value/loop/reduction support
│   ├── emit/                     # codegen, compiler facade, Ruby-method support emitters
│   ├── verify/                   # formal/verification models and Rails lifecycle checks
│   ├── profile/                  # profiling command/model/emission
│   └── drive/                    # CLI features: inspect, compat, project, rails, targets, cache
├── viewer/                       # separate Blood package / workspace member (as-is)
├── host/
│   ├── README.md
│   └── rails/                    # moved from rails/: Ruby + JRuby/C host bridge
│       ├── README.md
│       ├── extract.rb, host.rb, project.rb, lifecycle.rb, workers.rb,
│       ├── replay.rb, once.rb, jvm_host.rb
│       └── batch.h, jvm.c
├── test/
│   ├── README.md
│   ├── run.sh                    # single Ruby/differential + shell test runner
│   ├── language/                 # 14 differential tests
│   ├── runtime/                  # 13 differential tests
│   ├── optimizations/            # 15 differential tests
│   ├── rails/                    # 3 differential tests
│   ├── projects/                 # 2 differential tests
│   ├── targets/                  # 1 differential test
│   ├── external/                 # 3 opt-in tests (chatwoot*, rails_boot)
│   └── scripts/                  # 4 shell harnesses
├── bench/
│   ├── README.md
│   ├── programs/{arrays,loop,puts}.rb
│   ├── harnesses/{rails_batch,rubyspec,spinel}.rb
│   └── targets.mjs
├── examples/
│   ├── README.md
│   └── hello.rb, fib.rb, arrays.rb, typed.rb
├── tools/
│   ├── README.md
│   ├── check.sh                  # single check gate (extracted from flake check)
│   └── video/{hgb.rb,render.sh}  # moved from video/
├── pkg/                          # generated SDK copy (gitignored; do not edit)
└── build/ target/ hgb fib result # ignored build outputs
```

`docs/package.blood` or `.github` CI are added only in the phases below; no `package.blood` is placed inside `src/` subdirectories.

## 5. Source layout: exact 77-file mapping

All files keep `namespace hgb`; only paths change. Move all `*_tests.blood` beside their owners.

| Target folder | Files moved from `src/` | Purpose |
| --- | --- | --- |
| `src/` (root) | `main.blood` | CLI entry and command parsing; keep at root to minimize risk |
| `src/syntax/` | `lexer.blood`, `parser.blood` | Tokens and Ruby AST/parser |
| `src/check/` | `infer.blood`, `features.blood`, `poly.blood`, `visitor.blood`, `threads.blood` | Type inference and semantic/feature analyses |
| `src/passes/` | `optimize.blood`, `fold.blood`, `liveness.blood`, `preheader.blood`, `regions.blood`, `unroll.blood`, `scalar_updates.blood`, `affine.blood`, `affine_math.blood`, `dense_sweep.blood`, `rectangular.blood`, `sparse.blood`, `wide.blood`, `xor_stride.blood`, `modular_fold.blood`, `recurrence.blood`, `range_sum.blood`, `series_math.blood`, `parity.blood`, `chain.blood`, `scan.blood`, `text_fast.blood`, `invariant_call.blood`, `array_pool.blood`, `arena.blood`, `float_reads.blood` | Pass pipeline and all loop/array/value optimization passes |
| `src/runtime/` | `evaluate.blood`, `blocks.blood`, `runtime.blood`, `runtime_loop.blood`, `runtime_reduce.blood`, `visitor_runtime.blood`, `rack.blood` | Interpreter/runtime value and loop support |
| `src/emit/` | `compiler.blood`, `compiler_tests.blood`, `constants.blood`, `core.blood`, `primitives.blood`, `numeric.blood`, `integers.blood`, `buffers.blood`, `collections.blood`, `checksum.blood`, `hash.blood`, `sort.blood`, `round.blood`, `output.blood`, `format.blood`, `stderr.blood`, `argv.blood`, `value_objects.blood`, `file_support.blood`, `batch.blood`, `host.blood` | Codegen facade and Ruby-method/emitter support |
| `src/verify/` | `model.blood`, `model_tests.blood`, `array_model.blood`, `array_model_tests.blood`, `lifecycle.blood`, `workers.blood` | Verification models (`verify` dependency) and Rails lifecycle/worker checks |
| `src/profile/` | `profile.blood`, `profile_emit.blood`, `profile_build.blood` | Profile model, emission, and runtime build |
| `src/drive/` | `inspect.blood`, `compat.blood`, `project.blood`, `rails.blood`, `targets.blood`, `native_cache.blood` | CLI modes and driver/ABI/build-cache orchestration |

Total: 1 + 2 + 5 + 26 + 7 + 21 + 6 + 3 + 6 = 77 files.

### Pass-driver allowlist update (`profile_build.blood`)

Replace the flat `for name in [...]` loop with explicit `(source_relative_path, destination_name)` pairs while keeping the same 18-file allowlist:

| New source path | Destination basename |
| --- | --- |
| `syntax/lexer.blood`, `syntax/parser.blood` | `lexer.blood`, `parser.blood` |
| `check/infer.blood`, `check/poly.blood`, `check/features.blood` | `infer.blood`, `poly.blood`, `features.blood` |
| `passes/fold.blood`, `passes/affine_math.blood`, `passes/series_math.blood`, `passes/recurrence.blood` | same basenames |
| `runtime/runtime.blood`, `runtime/evaluate.blood`, `runtime/blocks.blood`, `runtime/rack.blood`, `runtime/runtime_loop.blood`, `runtime/runtime_reduce.blood` | same basenames |
| `profile/profile.blood` | `profile.blood` |
| `emit/format.blood`, `emit/round.blood` | `format.blood`, `round.blood` |

Read each source from `std.path.join(src_subdir, file)` and write to the temporary package using the flat basename, preserving the explicit trust allowlist. Do not widen this to a recursive copy in the first move.

### Stage-folder structure for later file splits

Do the folder move first, then split megafiles incrementally:

- `src/syntax/parser.blood` → keep as facade (`Program`, `Parser`, `parse`, `parse_service`, `parse_tokens`) plus `src/syntax/parser/` for literals, expressions, statements, and definitions/items. Convert shared `Parser.*` methods to free `priv fn`s first.
- `src/check/infer.blood` → keep `Type`, `Inference`, `infer` facade; move helpers to `src/check/infer/{types,methods,expressions,statements,facts}.blood` as needed.
- `src/emit/compiler.blood` → keep `compile`, `check_program`, `emit`, `emit_service`, `generate` facade; move `Emitter.expr` arm families, `Emitter.statements`, `Emitter.functions`/printing, and loop emitters into `src/emit/compiler/{emitter,expressions,statements,loops,functions}.blood`. Convert shared `Emitter.*` methods to free `priv fn`s first.
- `src/runtime/evaluate.blood` → split expressions, statements, and definitions under `src/runtime/evaluate/`; split `runtime.blood` values/methods/builtins if needed.
- `src/emit/compiler_tests.blood` stays sibling of `compiler.blood` initially; split tests by subject beside extracted files as new tests are added.
- New files should be one concern each (aim under ~800 lines where a natural seam exists), snake_case, no file-scope prefixes, no `foo/foo.blood`. Tests use sibling plural `*_tests.blood` with sentence titles.

## 6. Test layout

All 51 Ruby files plus 4 shell harnesses map as follows:

| Target | Files | Notes |
| --- | --- | --- |
| `test/language/` (14) | `syntax.rb`, `core.rb`, `strings.rb`, `text_selectors.rb`, `lists.rb`, `records.rb`, `objects.rb`, `modules.rb`, `blocks.rb`, `poly.rb`, `visitors.rb`, `value_objects.rb`, `files.rb`, `csv.rb` | Frontend and Ruby subset behavior |
| `test/runtime/` (13) | `runtime_values.rb`, `runtime_loops.rb`, `iteration.rb`, `integers.rb`, `numeric.rb`, `float_reads.rb`, `threads.rb`, `output.rb`, `kernels.rb`, `geometry.rb`, `field_steps.rb`, `hash_counts.rb`, `graphs.rb` | Runtime execution and feature behavior |
| `test/optimizations/` (15) | `affine.rb`, `dense.rb`, `dense_sweep.rb`, `rectangular.rb`, `scalar_updates.rb`, `sparse.rb`, `wide.rb`, `unroll.rb`, `scans.rb`, `text_fast.rb`, `buffers.rb`, `collections.rb`, `arena.rb`, `array_pool.rb`, `sort.rb` | Pass/output differential tests |
| `test/rails/` (3) | `rails.rb`, `workers.rb`, `rack.rb` | Default Nix/flake gate for Rails/Rack paths |
| `test/projects/` (2) | `project.rb`, `native_cache.rb` | `hgb run` project linking and native build cache |
| `test/targets/` (1) | `render.rb` | Target render checks |
| `test/external/` (3) | `chatwoot.rb`, `chatwoot_imports.rb`, `rails_boot.rb` | Opt-in, not in default gate; fix relative paths (`../../host/rails/replay`, repo-root `hgb`) |
| `test/scripts/` (4) | `optimizations.sh`, `profile.sh`, `targets.sh`, `blood_boot.sh` | Shell harnesses; compute repo root from `dirname "$0"/../..` where they rely on cwd |

Add:

- `test/README.md`: what each group covers, default vs external, how to run one file (`ruby --disable-gems test/<group>/<file>.rb ./hgb`), shell harness requirements, fixture expectations.
- `test/run.sh [HGB_BIN] [--group <name> | --external | --targets]`: runs the 48 default Ruby tests in the same order as the current flake check, then the three default shell harnesses (`profile.sh`, `blood_boot.sh`, `optimizations.sh`); `--external` runs the three opt-in external tests; `--targets` runs the manual wasm/cdylib `targets.sh`; default excludes both opt-in sets. Keep `HGB_BIN` resolution compatible with the Nix check (use `type -P hgb` or an explicit path for the runtime tests that need an executable path).
- `test/support/` only when duplication is worth extracting; do not create an empty directory just for appearance.

`test/sort.rb`'s default `../bench/spinel.rb` becomes `../../bench/harnesses/spinel.rb`; flake passes the path explicitly, so update both.

## 7. Host, benchmarks, examples, tools, docs

### Host (`rails/` → `host/rails/`)

Keep the Ruby/JRuby/C bridge cohesive in one directory; add `host/rails/README.md` documenting `extract.rb`, `host.rb`, `project.rb`, `lifecycle.rb`, `workers.rb`, `replay.rb`, `once.rb`, `jvm_host.rb`, `batch.h`, `jvm.c`, and the `HGB_RAILS_*` env contract.

Update paths in the same change:

- `flake.nix`: shellHook and wrapper `HGB_RAILS_FRONTEND` → `host/rails/extract.rb`; check invocation `test/rails.rb ... ${./host/rails}/replay.rb`; wrapper `HGB_RUNTIME_SRC` remains `${./src}`.
- `src/rails.blood`: fallback `dir/host/rails/$name`, error text `host/rails/extract.rb`.
- `src/host.blood`: error text `host/rails/host.rb`.
- `src/project.blood`: error text `host/rails/extract.rb`.
- `test/external/chatwoot*.rb`: `require_relative '../../host/rails/replay'` and `File.expand_path('../../hgb', __dir__)` (after test move).
- README/docs live references. Historical `docs/history/optimizations.md` can keep old paths verbatim with a note that paths predate the reorganization.

Splitting CRuby vs JRuby paths (`host/cruby`, `host/jruby`) is optional later; not needed for v1.

### Benchmarks

```text
bench/
├── README.md                  # suite table, exact commands, parity policy, output location
├── programs/arrays.rb
├── programs/loop.rb
├── programs/puts.rb
├── harnesses/rails_batch.rb
├── harnesses/rubyspec.rb
├── harnesses/spinel.rb
└── targets.mjs
```

- Keep all generated results under ignored `build/` (existing convention in README/flake); do not commit benchmark outputs.
- Update live references: flake check (`bench/puts.rb`, `bench/spinel.rb`), `test/optimizations/sort.rb` default, `test/scripts/targets.sh` (`examples/...`, `bench/programs/puts.rb`), README/docs moved sections. Historical log keeps old paths under a note.
- A machine-readable `bench/manifest.json` is optional once more suites exist; a README table is enough for 7 files.

### Examples

- Keep `examples/{hello,fib,arrays,typed}.rb` as Ruby compiler inputs.
- Add `examples/README.md` with exact commands.
- Add an examples smoke block to `tools/check.sh`: build and run `hello` (expect `Hello from hgb!` / `42`), `--diff`/compile the other examples using the same assertions currently inline in `flake.nix`.

### Tools

- `tools/check.sh`: single check gate. Extract the flake check body:
  1. `blood test src/ viewer/` (viewer only on macOS / when requested by flake),
  2. `blood check src/ viewer/`,
  3. `blood lint src/ viewer/`,
  4. `bash test/run.sh`,
  5. examples smoke + existing `--diff` checks (`examples/*.rb`, `bench/programs/puts.rb`).
  Accept `HGB_BIN`/`BLOOD_BIN` or use PATH; run from repo root.
- `flake.nix` check derivation calls `bash tools/check.sh` instead of embedding 130 lines; keep the `cp -R ${sdk} pkg` setup and `nativeBuildInputs` intact.
- `tools/video/` receives `video/hgb.rb` and `video/render.sh`; adjust `render.sh` to `cd "$(dirname "$0")/../.."` and `ruby tools/video/hgb.rb`; update README/docs command. Output remains `build/film/`.
- `tools/README.md` indexes the check script and video renderer.

### Docs

Move/retire root docs:

| Current file/section | Destination | Status header |
| --- | --- | --- |
| `OPTIMIZATION_PLAN.md` (whole file) | `docs/history/optimizations.md` | `Status: historical` (verbatim, note old paths) |
| durable methodology/current results from top of `OPTIMIZATION_PLAN.md` | `docs/performance.md` | `Status: normative` (extract carefully; link to history for raw runs) |
| `PLAN.md` | `docs/plans/rails-verification.md` | `Status: planning` |
| `ORGANIZATION_PLAN.md` (this file, after implementation) | `docs/plans/organization.md` | `Status: completed` |
| README "Try it" / overview | keep in `README.md` | — |
| README "Inspect or isolate an optimization" | `docs/guides/optimizations.md` | user guide |
| README "WebAssembly and libraries" | `docs/guides/targets.md` | user guide |
| README "Run a Ruby project", "Sinatra and Hanami", "Check types in Ruby" | `docs/guides/ruby-projects.md` | user guide |
| README "Boot a Rails application", "Check worker calls before boot", "Verify a Rails lifecycle" | `docs/guides/rails.md` | user guide |
| README "Compare native code with CRuby" | `docs/guides/differential-testing.md` | user guide |
| README "Inspect the compiler" | `docs/guides/compiler-inspection.md` | user guide |
| README "Ruby subset" | `docs/ruby-subset.md` | reference |
| README "Bloodshot short" | `docs/guides/demo-video.md` | guide |
| README "RubySpec differential checks" | `docs/guides/rubyspec.md` | guide |
| README "Loop, array and output benchmarks" | `docs/guides/benchmarks.md` | guide |
| README "Develop" | short quickstart stays in README; full commands in `docs/development.md` | guide |

Create `docs/README.md` as the index table (Page | Covers | Status), `docs/architecture.md` (pipeline table mapping `src/` folders, runtime modes, host/ABI boundary, invariants), `docs/testing.md` (unit vs differential vs external tests, commands), and `AGENTS.md` (short link-first repo map + exact commands + constraints from section 3; keep `<8 KiB`). Optionally add `CLAUDE.md` containing `@AGENTS.md`.

## 8. Implementation phases

Each phase is independently verifiable and should leave `nix flake check` green.

### Phase 0 — Baseline

- Confirm clean tree and record baseline: `nix flake check` (currently the full gate), plus `blood check src/ viewer/`, `blood test src/ viewer/`, `blood lint src/ viewer/` inside `nix develop`.
- Note the ignored/generated directories (`pkg/`, `build/`, `.blood/`, `hgb`, `fib`, `result`).

### Phase 1 — Docs, README, ignores, top-level metadata

1. Add `docs/` structure and move `PLAN.md`, `OPTIMIZATION_PLAN.md` as mapped above; split README into guides; add `docs/README.md`, `docs/architecture.md`, `docs/development.md`, `docs/testing.md`, `docs/performance.md`, and `AGENTS.md`.
2. Add `test/README.md`, `bench/README.md`, `examples/README.md`, `src/README.md`, `host/README.md` (after host move) and `tools/README.md` (with Phase 2/4).
3. Extend `.gitignore` with `/target/`, `/rubyspec_temp/`, `.DS_Store`, `.ruby-lsp/` (keep existing entries; `pkg/`, `build/`, `/hgb`, `/hgb-viewer`, `/fib`, `/result*`, `*.o`, `.blood/`).
4. Update all live links/references to moved docs; historical log paths stay verbatim with a note.
5. Move this plan to `docs/plans/organization.md`.

Verification: `git grep` for old root doc paths, broken relative links check, `git status` clean aside from intended moves; no code changed.

### Phase 2 — Tests and shared check script

1. Create `test/run.sh` with the default list extracted from `flake.nix` (48 Ruby tests + 3 shell harnesses), plus `--external` for the 3 opt-in tests and `--targets` for manual `targets.sh`.
2. Create `tools/check.sh` and make `flake.nix` check call it (preserving Nix sandbox behavior, viewer conditional, `--diff`/example assertions, and `nativeBuildInputs`). If extracting in one step is risky, first add scripts and call them alongside existing flake commands, then remove inline commands.
3. Move the 51 `.rb` files and 4 `.sh` files into the target `test/` groups; update `test/run.sh`, flake check paths, `test/sort.rb` default bench path, and `test/external/chatwoot*.rb` relative paths.
4. Move `bench/` files into `programs/`/`harnesses/` and update references at the same time (flake, `test/optimizations/sort.rb`, `test/scripts/targets.sh`, docs).

Verification: `bash tools/check.sh` and `nix flake check` pass with identical behavior; external tests still runnable manually with documented commands.

### Phase 3 — Source folders (no namespace/package change)

1. Create the `src/` subfolders and `git mv` all 77 files per the mapping; keep `src/main.blood` at root; keep `namespace hgb` in every file; add no `package.blood` under `src/`.
2. Update `src/profile_build.blood`'s 18-file allowlist to the new relative paths (and its comments/error text if needed); keep `HGB_RUNTIME_SRC` pointing at `src`.
3. Add `src/README.md` pipeline map and update live docs path references.

Verification: `blood check src/ viewer/`, `blood lint src/ viewer/`, `blood test src/ viewer/`, `bash tools/check.sh`, `nix flake check`; specifically run `test/scripts/profile.sh` (exercises the runtime allowlist) and target output tests.

### Phase 4 — Host move, big-file splits, video move

1. Move `rails/` → `host/rails/`; update every reference listed in section 3.4 and section 7 before running tests. Add `host/rails/README.md`.
2. Move `video/` → `tools/video/`; adjust `render.sh` and docs.
3. Split `parser.blood`, `compiler.blood`, `infer.blood`, `evaluate.blood` incrementally:
   - first convert shared `Type.method` helpers to free `priv fn`s / facade boundaries,
   - extract one arm family at a time into sibling folders (`syntax/parser/`, `emit/compiler/`, `check/infer/`, `runtime/evaluate/`),
   - keep `*_tests.blood` beside subjects; run scoped `blood test` + `tools/check.sh` after each extraction.
4. Optionally split `compiler_tests.blood` by subject once compiler sections are separated.

Verification: full `tools/check.sh` + `nix flake check`; Rails verification/Rack/project/external tests; `--diff` and examples smoke; viewer build.

### Phase 5 — CI, manifest hardening, and deferred decisions

1. Add `.github/workflows/ci.yml` (thin): `permissions: contents: read`, concurrency cancel, pinned `flake.lock`; run `nix flake check` (or a split job calling `tools/check.sh` with a pinned Blood 0.0.25 install) on Linux x86_64 and macOS arm64. Add `blood-lint.json` only after verifying its keys against Blood 0.0.25. Optional PR template/CODEOWNERS scoped to `.github/`, `flake.*`.
2. Audit and declare `caps`/`test_caps` on `package.blood` (derive from actual `needs`; keep test-only `verify` as `test_deps` if split), verify with `blood check/test/lint`.
3. Deferred decision (do separately): migrate `pkg/` SDK copying and workspace members to `package.lock`/`blood pkg fetch` or `blood-nix`; adopt only if Blood 0.0.25 is supported. Do not mix this with layout moves.
4. Deferred only if needed: split `hgb` into sub-packages at real `pub` boundaries, add `apps/viewer`, editor support, or website/skills scaffolds. The current single-package layout is appropriate until a reusable public API exists.

## 9. Acceptance criteria

- Top level contains only `README.md`, `AGENTS.md`, `package.blood`, `workspace.blood`, `flake.nix`, `flake.lock`, `.gitignore`, `.gitattributes`, `docs/`, `src/`, `host/`, `viewer/`, `test/`, `bench/`, `examples/`, `tools/`, optional `.github/`, and ignored `pkg/`/`build/` outputs.
- `src/` contains `main.blood`, `README.md`, and stage folders only; all 77 original source files are accounted for in the mapping; every file still declares `namespace hgb`; no `package.blood` exists under `src/`.
- `profile_build.blood` copies the same 18 files by their new relative paths and profile builds/tests pass.
- `rails/` no longer exists at root; `host/rails/` is wired through flake, source fallback/messages, tests, and docs; Rails/Rack/project tests pass.
- Tests are grouped under `test/` with `test/run.sh`; external tests are documented and excluded by default; shell harnesses live in `test/scripts/`; no test file is lost or renamed without path updates.
- `bench/` is documented and grouped; `examples/` has a README and smoke coverage; `tools/check.sh` is the single local/Nix check gate.
- Root docs are slim; `docs/README.md` indexes all moved content; `OPTIMIZATION_PLAN.md` historical text is preserved under `docs/history/`; no stale live links remain.
- `nix flake check` and `tools/check.sh` pass after every phase; working tree contains no tracked build outputs (`hgb`, `fib`, `result*`, `build/`, `target/`, `pkg/`).
- `viewer/` remains an independent workspace package and builds.

## Implementation notes

- All 77 original `src/*.blood` files were moved into stage folders while preserving `namespace hgb`; new sibling unit tests cover optimization selection, affine/series/recurrence math, lexer literals/keywords, feature path handling, poly helpers, chain/carry helpers, stderr emission, evaluator integer operators, lifecycle transitions, profile shapes, and inspection stages (36 hgb unit tests total, 41 including viewer tests).
- `tools/coverage.sh` runs Blood unit tests in debug native, release+guard, and VM lanes, then the grouped differential suite; `tools/check.sh` calls it so local, Nix, and CI gates share all default coverage lanes. Optional sanitizer lanes are local-only (`HGB_SANITIZERS=1`) because sanitizer tests hang under the wrapped Nix Clang target setup.
- `test/run.sh` implements grouping plus `--external` and `--targets` opt-in modes; external tests remain skipped unless their documented env variables/fixtures are supplied.
- `flake.nix` delegates the check to `tools/check.sh`; manifests declare explicit `caps`/`test_caps` for `hgb` and viewer grants matching capabilities.
- Public-release metadata added: MIT `LICENSE`, `SECURITY.md`, and a SHA-pinned `.github/workflows/ci.yml` matrix (`ubuntu-latest`, `macos-latest`) running `nix flake check`.
- Megafile splits completed: `parser.blood` → `parser.blood`, `parser_expression.blood`, `parser_statement.blood`, `parser_program.blood`; `compiler.blood` → `compiler.blood`, `compiler_analysis.blood`, `compiler_expr.blood`, `compiler_calls.blood`, `compiler_statements.blood`, `compiler_functions.blood`; `infer.blood` → `infer.blood`, `infer_builtins.blood`, `infer_statements.blood`; `evaluate.blood` → `evaluate.blood`, `evaluate_expression.blood`. All resulting files stay under 700 lines, file-local `Parser.*`/`Emitter.*`/`Inference.*` methods were converted to `parser_*`/`emitter_*`/`inference_*` free helpers with call sites updated, and `profile_build.blood`'s runtime allowlist includes every split runtime source.

## Appendix: representative sources

- Reference implementation: `anomalyco/blood` — package/workspace model, compiler stage map, co-located tests, docs/AGENTS conventions, tooling/CI/release patterns, apps/bench/examples separation.
- Large workspaces/apps: `context-dot-dev/blood-browser` (layered `pkg/`, capability-free core, area test runners, packaging separate), `Porabuild/PoraUI` (pure packages vs gallery/examples/checks, generated registries, lockfile), `saboorsarem/Blood-Office` (single-package app layers, scripts/docs split), `tuancookiez-hub/bone-native` (framework vs host-entry packages, generated bindings drift checks), `G-man3207/Hemoglobin` (compiler/parser split by construct, co-located tests, platform edges).
- Compiler/VM/language implementations: `yvescomputer/v8-blood` (stage folders + namespaces, co-located unit tests, stage tools), `selvan/bloodmoon` (compiler/isa/mem/runtime/vm folders), `johnnymakhoul/sang` (flat anti-pattern), `ryuzcorp/bless`/`blade` (workspace packages by capability/process + e2e suites), `compiler-inspection` patterns from `bloodpdf`, `Dora`, `BloodDB`, `Murmur`, `Retina`.
- Packaging/tooling: `grisetio/blood-nix` (hermetic Nix builder, lockfile, no checked-in `pkg/`), `Bloodstream`/`Murmur`/`Retina` (single check/script gate), `blood-scanner` (lint config, pinned CI action, generated docs check), `BloodDB` (Makefile, temp-package binding staging, oracle separation), `blood-computer-use`/`blood-transfusion` (multi-artifact repos and protocol/host boundaries), `hashgraph-online/awesome-blood` and sibling lists (ecosystem taxonomy and verification conventions).
