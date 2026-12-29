# Tools

- `check.sh` — shared check gate used by local development, `nix flake check`, and CI: Blood check/lint, `tools/coverage.sh`, examples smoke checks, and `--diff` checks.
- `coverage.sh [HGB]` — multi-lane test coverage: Blood unit tests in debug native, release+guard, and VM lanes, then `test/run.sh` differential/shell groups. Set `HGB_SANITIZERS=1` outside Nix to add ASan, UBSan, and TSan lanes (wrapped Nix Clang targets hang sanitizer tests).
- `video/hgb.rb`, `video/render.sh` — Bloodshot demo video project generator and renderer (outputs to `build/film/`).
- `release/package.sh` — build and smoke-test a [portable release](../docs/development.md#building-a-release) for the current host.

Run the check gate from the repository root:

```sh
bash tools/check.sh
```

[`check.sh`](check.sh) uses `HGB_BIN` if set, then `hgb` on `PATH`, then `./hgb`. If none is available it builds `build/hgb`. To check a local build explicitly, run `HGB_BIN=./hgb bash tools/check.sh`. Set `HGB_VIEWER=1` on macOS to include viewer Blood tests. See [Development](../docs/development.md) and [Testing](../docs/testing.md).
