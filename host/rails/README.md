# Rails host bridge

Files here run at compile time or host runtime; they are not part of the Blood package:

| File | Role |
| --- | --- |
| `extract.rb` | Prism-based project and Rails verification extraction. |
| `project.rb` | Static `require_relative` project linker. |
| `lifecycle.rb` | Interprets enum lifecycle actions for verification models. |
| `workers.rb` | Static Active Job worker call/queue checks. |
| `flow.rb`, `flow_writes.rb` | Guard, batch and overlapping-write extraction for `verify --flow`. |
| `bugs.rb`, `bug_replay.rb` | Prism method extraction for `verify --bugs` and opt-in CRuby replay for trusted code. |
| `replay.rb`, `once.rb` | Replay and harness helpers for external tests. |
| `host.rb`, `jvm_host.rb`, `jvm.c`, `batch.h` | CRuby/JRuby host preparation and JNI/native batch bridge. |

Environment contract:

- `HGB_RAILS_FRONTEND` — path to `extract.rb` (set by Nix shell/wrapper; fallback is `<exe dir>/host/rails/`).
- `HGB_RAILS_RUBY` — Ruby executable for host scripts (default `ruby`).

Run the offline regression gate with `ruby --disable-gems test/rails/rails.rb ./hgb host/rails/replay.rb`. See [Rails guide](../../docs/guides/rails.md) and [Rails verification plan](../../docs/plans/rails-verification.md).
