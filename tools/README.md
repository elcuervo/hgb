# Tools

- `check.sh` — shared check gate used by local development, `nix flake check`, and CI: Blood check/lint, `tools/coverage.sh`, examples smoke checks, and `--diff` checks.
- `coverage.sh [HGB]` — multi-lane test coverage: Blood unit tests in debug native, release+guard, and VM lanes, then `test/run.sh` differential/shell groups. Set `HGB_SANITIZERS=1` outside Nix to add ASan, UBSan, and TSan lanes (wrapped Nix Clang targets hang sanitizer tests).
- `video/hgb.rb`, `video/render.sh` — Bloodshot demo video project generator and renderer (outputs to `build/film/`).

Run the check gate from the repository root:

```sh
bash tools/check.sh
```

By default `check.sh` uses `hgb` from the environment/`PATH` (or builds one if `HGB_BIN` is set). Set `HGB_VIEWER=1` on macOS to include viewer Blood tests. See [Development](../docs/development.md).
