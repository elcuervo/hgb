# Architecture

hgb is an ahead-of-time Ruby compiler written in Blood. It parses Ruby, infers one concrete signature per method, emits Blood source, and invokes `blood build` to produce a standalone native executable, library, or WebAssembly module. Normal compilation and native execution do not require Ruby.

## Compiler pipeline

For a single Ruby file, start at the [CLI entry point](../src/main.blood):

1. The [lexer and parser](../src/syntax/) turn Ruby source into a `Program`.
2. The [compiler](../src/emit/compiler.blood) folds constants and [infers types](../src/check/). It keeps the program and its types together in `Checked`.
3. The [emitter](../src/emit/) uses those types and [optimization passes](../src/passes/) to generate Blood source for `blood build`.

[Inspect the stages](guides/compiler-inspection.md) without running the Ruby program, or use the [source map](../src/README.md) to locate individual modules.

## Workspace

The [root package](../package.blood) owns `src/` and the `hgb.main` entry point. Stage folders share `namespace hgb`; they do not contain nested manifests. Blood methods are file-local, so split modules share private free functions (`parser_*`, `emitter_*`, `inference_*`) across files. Keep `mut` explicit where required.

The [workspace](../workspace.blood) also includes the [viewer](../viewer/package.blood) and SDK packages. The viewer depends on `hgb`, never the reverse. The [development shell](development.md) copies the pinned SDK into the ignored `pkg/` directory; do not edit or commit it.

## Runtime modes

- **AOT native executables**: the default compilation path. Generated Blood uses the fixed native runtime and selected optimization passes.
- **Libraries and WASM**: `--target wasi`, `wasm`, or `cdylib` emit freestanding modules, libraries, ABI JSON and headers. See [Targets](guides/targets.md).
- **Blood-only interpreter**: `hgb run FILE.rb --runtime blood` and `hgb rails APP --runtime blood` interpret a Ruby subset in the Blood executable without Ruby, Prism, or a JVM. It executes trusted source and stops on unsupported operations. See [Rails](guides/rails.md).
- **[Interactive Ruby](../README.md#try-ruby-interactively)**: `hirb` (`hgb hirb`) keeps a Blood interpreter and top-level scope alive across inputs. It evaluates each submission once, without replaying prior side effects. This tests runtime behavior, not AOT compatibility.
- **Profile-built native workers**: a trained profile plus the explicitly allowed runtime sources builds a separate self-contained interpreter + native workers. `src/profile/profile_build.blood` reads source paths from `HGB_RUNTIME_SRC` using an explicit allowlist; keep that list synchronized when moving runtime, parser, inference or pass sources.
- **Hybrid Rails hosts**: `hgb rails APP` embeds CRuby (default) or JRuby (`--runtime jruby`) to run Rails and gems while optionally linking AOT-compiled scalar services. See [Rails](guides/rails.md).

## Host and external boundary

The [Rails host bridge](../host/rails/README.md) keeps Prism extraction, project linking, lifecycle and worker checks, and the CRuby/JRuby hosts outside the Blood package. The compiler locates the bridge through `HGB_RAILS_FRONTEND` (set by the Nix wrapper or shell) or `host/rails/` relative to the executable.

## Invariants

- Numerical checks remain explicit: signed 64-bit integer overflow is a diagnostic/trap except for documented bounded widening paths; division/modulo by zero traps.
- Unsupported Ruby constructs fail compilation with source position; they are not silently ignored.
- `--diff` runs trusted programs on both sides; never feed untrusted code to it.
- Profile files and cached compiled entries are private source or executable data; use private cache/report locations.
- Verification models make statements about a finite model, not a deployed application; see [Rails verification plan](plans/rails-verification.md) and [Rails guide](guides/rails.md).
