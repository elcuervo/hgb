# hgb documentation

| Page | Covers | Status |
| --- | --- | --- |
| [README](../README.md) | Project overview and quickstart | Current |
| [Architecture](architecture.md) | Compiler pipeline, source layout, runtime modes, host boundary | Current |
| [Development](development.md) | Nix shell, builds, `pkg/` SDK copy, environment variables | Current |
| [Testing](testing.md) | Blood unit tests, differential tests, external tests, check gate | Current |
| [Performance](performance.md) | Current benchmark methodology and recorded results | Current |
| [Ruby subset](ruby-subset.md) | Supported Ruby syntax and semantics | Reference |
| [Optimization workflow](guides/optimizations.md) | Inspect passes, isolate a pass, bisect a diff | Guide |
| [Targets](guides/targets.md) | WASI, WebAssembly, cdylib and C/JS bindings | Guide |
| [Ruby projects](guides/ruby-projects.md) | `hgb run`, project linking, Sinatra/Hanami services | Guide |
| [Rails](guides/rails.md) | Hybrid boot, Blood-only interpreter, Rack, workers, lifecycle verification | Guide |
| [Compiler inspection](guides/compiler-inspection.md) | `--inspect`, viewer stages, model lab | Guide |
| [Differential testing](guides/differential-testing.md) | `--diff`, RubySpec checks, comparison policy | Guide |
| [Benchmarks](guides/benchmarks.md) | Loop, array, output and Spinel benchmarks | Guide |
| [Demo video](guides/demo-video.md) | Bloodshot short renderer | Guide |
| [Rails verification plan](plans/rails-verification.md) | Roadmap and limits for verification and Rails boot | Planning |
| [Organization plan](plans/organization.md) | Repository layout implementation plan | Completed |
| [Optimization history](history/optimizations.md) | Historical optimization logs and measurements | Historical |
| [License](../LICENSE) | MIT license | Current |
| [Security](../SECURITY.md) | Trust model and vulnerability reporting | Current |

Status values: **Current** for maintained reference pages, **Guide** for task walkthroughs, **Reference** for language subset details, **Planning** for active roadmaps, **Completed** for implemented plans, and **Historical** for immutable logs retained for provenance. Historical pages keep commands and paths from the revision they describe.
