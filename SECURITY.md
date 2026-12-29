# Security

## Supported versions

Security fixes target the current `main` branch and the latest `0.1.x` release line.

## Reporting a vulnerability

Report vulnerabilities through GitHub's private vulnerability reporting / Security Advisory feature for `elcuervo/hgb` (Security tab → Report a vulnerability). Do not open a public issue with exploit details before a fix is available. Include affected version/commit, reproduction steps, expected impact, and whether untrusted input is involved.

## Trust model

hgb is a compiler for trusted source code, not a sandbox:

- Generated executables and `--diff` run the input program. Only compile, diff, replay, or benchmark trusted deterministic code.
- `--bugs --replay` can execute isolated Ruby method bodies and selector blocks from both revisions in CRuby. The temporary directory and timeout are not a sandbox. Use only trusted inputs and keep reports private: they include paths, names, numeric inputs and source locations.
- `hgb run PROJECT --diff`, external test scripts, and benchmark harnesses execute both CRuby and native binaries; use pinned checkouts and isolated output directories.
- Profile files (`--profile-out`) contain private source text and runtime shapes; build caches/cache directories contain compiled program data. Keep them private and clear them when needed (`HGB_CACHE=0` or delete `${XDG_CACHE_HOME:-$HOME/.cache}/hgb`).
- Blood-only Rails interpretation and hybrid CRuby/JRuby hosts execute application code and gems with the privileges of the launching user. The host does not bundle or sandbox the application, Ruby, JVM, or gems.
- `host/rails/` scripts are selected through `HGB_RAILS_FRONTEND` or the executable's `host/rails/` fallback; point the variable only at trusted repository files.
- Profile runtime builds copy an explicit allowlist from `HGB_RUNTIME_SRC`; do not expand or point it at untrusted sources.
- `printf` format strings, Rails lifecycle proofs, and worker checks are static analyses over stated models/assumptions; they are not certificates for a deployed application.
- Dependencies are pinned by `flake.lock` and `workspace.blood` (`toolchain: "0.0.26"`); keep toolchains and package sources matched.

## Dependency and supply-chain notes

- The Nix flake fetches Blood 0.0.26 and its `pkg/` sources by fixed hashes. `pkg/` is generated and ignored.
- GitHub Actions in `.github/workflows/` are pinned to commit SHAs. Keep dependency updates intentional and review workflow changes.
- The parser and runtime reject unsupported or invalid constructs instead of silently dropping them; report cases where invalid input is accepted or a diagnostic lacks source position.
