# Tests

Default tests are CRuby differential tests: each compiles fixtures with hgb and compares exit status, stdout, and stderr against CRuby (`ruby --disable-gems`).

Run all default tests (48 Ruby tests + 3 shell harnesses):

```sh
bash test/run.sh ./hgb
# in Nix
bash test/run.sh "$(type -P hgb)"
```

Run one file or group:

```sh
ruby --disable-gems test/language/syntax.rb ./hgb
bash test/run.sh ./hgb --group optimizations
```

Modes:

- `--group <language|runtime|optimizations|rails|projects|targets>` — run one test group.
- `--external` — run `external/chatwoot.rb`, `external/chatwoot_imports.rb`, `external/rails_boot.rb`. These require pinned checkouts or installed engines/gems and are not part of the default gate.
- `--targets` — run `scripts/targets.sh`; requires wasm-capable clang/wasm-ld, Node, and Ruby.

Groups:

- [`language/`](language/) — syntax, strings, files, objects and other Ruby subset behavior.
- [`runtime/`](runtime/) — values, loops, iteration, numbers, output, threads, kernels and graphs.
- [`optimizations/`](optimizations/) — pass/output differential tests.
- [`rails/`](rails/) — Rails/Rack/worker paths included in the default Nix gate.
- [`projects/`](projects/) — `hgb run` project linking and native build cache.
- [`targets/`](targets/) — target render checks.
- [`external/`](external/) — opt-in Chatwoot and full Rails boot checks.
- [`scripts/`](scripts/) — shell harnesses (`profile.sh`, `blood_boot.sh`, `optimizations.sh`, `targets.sh`).

Full gate:

```sh
bash tools/check.sh
```

Blood unit tests live beside sources in [`src/`](../src/) and [`viewer/`](../viewer/) as `*_tests.blood`. Run `blood test src/` for the compiler. See [Testing](../docs/testing.md) for viewer tests and coverage expectations.
