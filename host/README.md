# Host bridge

`host/rails/` contains the Ruby, JRuby, and C support scripts invoked by `hgb run`, `hgb rails`, and `hgb verify`:

- `extract.rb` — Prism extraction for project linking and Rails verification rules.
- `project.rb` — project linker entry.
- `lifecycle.rb`, `workers.rb` — Rails lifecycle/worker static checks.
- `replay.rb`, `once.rb` — replay/loop helpers.
- `host.rb`, `jvm_host.rb`, `jvm.c`, `batch.h` — hybrid CRuby/JRuby host and JNI/batch bridge.

Discovery uses `HGB_RAILS_FRONTEND` (set by `flake.nix`) or the executable-relative `host/rails/` fallback in `src/drive/rails.blood`. `HGB_RAILS_RUBY` selects the Ruby executable (default `ruby`).

See [host/rails/README.md](rails/README.md).
