# Rails verification plan

Status: planning — roadmap and recorded experiments for Rails verification and boot.

Goal: check stated business rules against Rails source without booting an application, running migrations or requiring hgb to compile Rails. Keep verification separate from the Ruby AOT frontend. Treat the result as a statement about a model, never a certificate for a deployed app.

## First vertical slice: one enum on one record

- [x] `host/rails/extract.rb` parses files with Prism, selects rules and actions, and resolves literal enum or schema defaults. No target code runs during verification.
- [x] `host/rails/lifecycle.rb` interprets the supported method subset for every input label. Each `rows[state][action]` contains `original` and `fresh` edges with destination, line and clock-refresh flag. Every row is total, including guarded no-ops. Unknown operations in selected actions stop extraction for that enum.
- [x] `src/verify/lifecycle.blood` explores the table with `verify.Model`. The state includes a terminal-exit flag so a cycle back to a known label cannot hide a violation. `forbid` includes the initial state. An unreachable `terminal` is inconclusive.
- [x] `src/drive/rails.blood` handles CLI results and JSON. `host/rails/replay.rb` compares an observed trace with a witness using only caller-supplied actions. `test/rails/rails.rb` is the offline Nix integration gate; `test/external/chatwoot.rb` is an opt-in external replay.
- [x] Exercised two unmodified Rails projects. The conversation counterexample below falsifies a deliberately chosen policy. The separate import replay demonstrated a stale progress write on the pinned Chatwoot revision.

## Reproduce the real-project checks

Use the pinned revisions so changes to upstream code do not silently change the experiment. From the hgb root:

```sh
nix develop -c blood build hgb.main -o hgb
mkdir -p build
for repo in chatwoot/chatwoot basecamp/fizzy; do
  case "$repo" in
    chatwoot/*) rev=08c1f4657840b9f72a8e2ddc1f5553b190f40ce0 ;;
    basecamp/*) rev=76610ac2e6dd45af17480f3d3488b54684c21d97 ;;
  esac
  dest=build/${repo#*/}
  git init -q "$dest"
  git -C "$dest" fetch --depth 1 "https://github.com/$repo.git" "$rev"
  git -C "$dest" checkout --detach FETCH_HEAD
done

./hgb verify build/chatwoot --actions toggle_status --terminal Conversation.status=resolved
./hgb verify build/chatwoot --actions toggle_status --forbid Conversation.status=snoozed
./hgb verify build/chatwoot --actions 'abandon!' --initial processing --serialized \
  --inputs '{"data_type":"contacts","source_provider":null}' --age 899 --forbid DataImport.status=abandoned
./hgb verify build/fizzy --actions mark_completed --terminal Export.status=completed
./hgb verify build/fizzy --actions build --terminal Export.status=completed
```

| Project / action | Observed result |
|---|---|
| [Chatwoot](https://github.com/chatwoot/chatwoot/blob/08c1f4657840b9f72a8e2ddc1f5553b190f40ce0/app/models/conversation.rb#L178-L183) `toggle_status` | `VIOLATED` (1): `open → resolved → open`, both writes at line 180. [Upstream specs](https://github.com/chatwoot/chatwoot/blob/08c1f4657840b9f72a8e2ddc1f5553b190f40ce0/spec/models/conversation_spec.rb#L383-L407) explicitly require reopening. |
| Same action, forbid `snoozed` | `PROVED` (0): 2 reachable states, 2 edges starting at `open`. |
| Chatwoot `DataImport#abandon!` | Legacy processing record: `PROVED` (0) at 899 seconds, `VIOLATED` (1) at 900 and 901 seconds. The inclusive threshold is intentional. Without the serialization assumption the result stays `UNKNOWN` (2). |
| [Fizzy](https://github.com/basecamp/fizzy/blob/76610ac2e6dd45af17480f3d3488b54684c21d97/app/models/export.rb#L20-L37) `Export#mark_completed` | `PROVED` (0): `completed` stays terminal under this action alone; 2 states, 2 edges from `pending`. |
| Fizzy `Export#build` | `UNKNOWN` (2): method-level rescue and external operations, line 20. |

Chatwoot: 129 Ruby files, 41 direct enum declarations discovered. Fizzy: 186 files, 9 declarations. These are inventory counts, not proof counts. Discovery excludes enum declarations inside concern blocks. A proof covers the indicated in-memory projection only, not callbacks, failed saves, job scheduling, other callers, or concurrent transactions.

### Replay and local checks

Run replay **only on trusted source**. It executes Chatwoot’s enum and method on a minimal Active Record class backed by in-memory SQLite, not the full Chatwoot stack. No project database or services are needed. Tested with Ruby 3.4.13, Active Record 8.1.4.1 and sqlite3 2.11.0.

```sh
gem install --no-document --install-dir "$PWD/build/replay-gems" activerecord:8.1.4.1 sqlite3:2.11.0
GEM_PATH="$PWD/build/replay-gems:$(gem env gempath)" ruby test/external/chatwoot.rb build/chatwoot
nix develop -c ruby --disable-gems test/rails/rails.rb ./hgb host/rails/replay.rb
nix build ".#checks.$(nix eval --impure --raw --expr builtins.currentSystem).default" --no-link
```

The replay observed the same three persisted labels after reloading the record at each step. The packaged check passed on Apple Silicon: 20 Blood tests, type checking, zero lint findings, Rails CLI regression cases, and CRuby native comparisons including the 628 folding cases.

## Guarded imports and a stale worker finding

- [x] Inline pure predicate helpers, check literal membership, fixed input attributes and `updated_at` comparisons. `--serialized` permits a single `with_lock` block with optional `reload` on a clean record. Freeze time through the search. Blood remembers when a successful enum write refreshed `updated_at`, including across cycles. Each proof covers only the stated input partition.
- [x] Compare seven import cases against Active Record: legacy before/at/after 15 minutes, active and completed Intercom, Freshdesk, and managed CSV. Separately check a stale model instance and a rejected update. These are replay checks, not proofs about transactions.
- [x] Test a delayed contacts page against abandonment and run replacement. **The old worker still changes progress.** This is an observed PostgreSQL result, not a proof that Blood enumerated concurrent schedules.

[Upstream specs](https://github.com/chatwoot/chatwoot/blob/08c1f4657840b9f72a8e2ddc1f5553b190f40ce0/spec/services/data_imports/intercom/importer_spec.rb#L657-L704) require superseded workers not to publish stale stats. On the pinned revision, [the contacts page](https://github.com/chatwoot/chatwoot/blob/08c1f4657840b9f72a8e2ddc1f5553b190f40ce0/app/services/data_imports/importer.rb#L87-L95) publishes `total_count` before checking whether the import stopped. [`persist_stats`](https://github.com/chatwoot/chatwoot/blob/08c1f4657840b9f72a8e2ddc1f5553b190f40ce0/app/services/data_imports/importer.rb#L1355-L1363) reloads under a row lock but does not check the status or run identifier before `update_columns`.

1. Pause a processing Intercom importer at its page request. Advance the frozen clock from 899 to 900 seconds since the last update.
2. On another instance, either replay hgb's `abandon!` witness or call the real `DataImports::RetryService` to rotate the run ID. Capture the persisted row.
3. One second later, deliver the old response. With `total_count: 2`, `stats.contacts.total` changed from 1 to 2 and `updated_at` advanced one second in both cases. The abandoned/pending status, cursor and run metadata were preserved. With the same contacts but no total, neither write occurred.

Reproduce using the trusted checkout and Ruby environment above, with `initdb` and `pg_ctl` on PATH (tested PostgreSQL 18.7, `pg` 1.7.1). The probe starts and removes a private socket-only PostgreSQL cluster. It executes the community importer and retry service with selected model methods, real locks and an injected page response, not a network request or the full Rails job stack.

```sh
gem install --no-document --install-dir "$PWD/build/replay-gems" pg:1.7.1
GEM_PATH="$PWD/build/replay-gems:$(gem env gempath)" ruby test/external/chatwoot_imports.rb build/chatwoot
```

Exit 3 indicates a stale write, 0 means no stale writes observed; other errors are not findings. In a disposable copy, putting `next if inactive_import_run?` immediately inside `persist_stats`'s `@data_import.with_lock` stopped both writes. The active-worker control still persisted a page total and completion cursor. This was a focused experiment, not a full upstream fix or a check of other worker paths. The original checkout is unchanged.

## Native project execution

- [x] Add `hgb run` for explicit Ruby entrypoints and directories with `main.rb`. Statically resolve `require_relative`, included helpers and singleton methods. Compile reachable methods with Blood, including `ARGV` reads and scalar interpolation. Reject unsupported file initialization rather than silently removing its effects.
- [x] Compare original CRuby execution to the native binary, not a Ruby translation of the linked program. Run `ruby --disable-gems test/projects/project.rb ./hgb` for the isolated fixture and append `build/chatwoot build/fizzy` for the app checks. These exercise `CacheKeysHelper#get_prefixed_cache_key`, `PaginationHelper#pagination_frame_id_for` and two `table_name_prefix` methods, not full Rails boot.

## Full Rails boot (hybrid)

- [x] `hgb rails ROOT` embeds the app's CRuby for Rails, gems and dynamic dispatch. `--native app/services/pricing.rb` links a Blood static library into the same executable; `-o PATH` saves the host. Only explicitly selected scalar methods are AOT compiled. No change to `hgb run`'s Ruby-free output.
- [x] `ruby test/external/rails_boot.rb ./hgb` generates a full `rails/all` application with the Rails 8.1 generator, exercises a real route, controller and SQLite model, and compares JSON with `bin/rails runner`. It verifies the native method owner as well as values, wrong argument types, a second thread, stale sources and incompatible annotations. This does not establish that Chatwoot or Fizzy boots.
- [x] Boot `rails/all` without CRuby using `--runtime jruby`. The Blood parser reads typed singleton methods directly; JRuby hosts the framework and JNI invokes statically linked Blood exports. Reproduce with `jruby test/external/rails_boot.rb ./hgb` (JRuby 10.1.3.1, JDK 21, Rails 8.1.4.1, JDBC SQLite adapter 81.0.pre1). This removes CRuby, not the need for a dynamic VM.
- [ ] Expand native service coverage to multiple classes, strings, and checked errors. Compare the same request before and after each opt-in. Run a pinned upstream app with its real Ruby, bundle and disposable services; keep untested app stacks distinct from generated Rails fixtures.

## Rails boot with Blood only

- [x] Run the real `config/environment.rb` and its nested requires without Prism, a Ruby executable, `libruby`, JRuby or the JVM. Resolve installed lockfile entries and RubyGems stub require paths. Trace native libraries separately from executed Ruby files.
- [x] Exercise unmodified Rails, Active Record and Active Support version methods, `Concurrent::Map` and `Concurrent::Hash` reads/writes, Active Support reserved names and `Hash#deep_merge?`, and `I18n::InvalidLocale` construction. The versioned integration check expects Rails 8.1.4.1. Run `bash test/scripts/blood_boot.sh ./hgb "$PWD/build/ledger" "$PWD/build/replay-gems"`; omit the last two arguments for the isolated checks.
- [ ] Continue from `PATH='' GEM_HOME="$PWD/build/replay-gems" ./hgb rails build/ledger --runtime blood --trace`. The app enters `active_support/i18n` via the inflector. I18n 1.15.2 defines its interpolation patterns in `lib/i18n/interpolate/ruby.rb`. Support regexp literals, `Regexp.union`, capture groups and block-backed hash defaults; check escaping and missing keys against I18n's actual interpolation methods.
- [ ] Implement deferred constant loading, general blocks/yield, dynamic method definition and the framework's initializer ordering. Do not skip unsupported requires, replace framework code with fixture-specific answers or report initialization on successful file loading alone.
- [ ] Acceptance: run the generated `rails/all` environment to `Rails.application.initialized?`, serve the existing controller and compare its persisted SQLite response to the hybrid fixture. Require an empty executable search path and no linked Ruby or JVM, and report any extension that still needs a native implementation.

### Application slice: Rack and jobs

- [x] Run `hgb verify "$app" --workers --worker-base Unsplash::Worker --iteration-module Iterable --queues config/queues/redis --json` without Rails. On the Unsplash checkout, 940 Ruby files yielded 64 matching job declarations, 29 literal queue declarations and 56 checked calls. No mismatch in that set. The other 80 constant calls were not checked; this is not coverage of Waka, grouped jobs, SQS, all scheduled jobs or serializers.
- [x] Use `RUBYLIB="$app/lib"` and `run ... --runtime blood --get` to load unmodified `acl/base`, `acl/permit_localization` and `acl/permit_plus`. An external loopback HTTP adapter supplied three GETs to the interpreter, with test client inputs and a terminal observer. The two middleware flags distinguished no client, localization only and both permissions. This exercised the middleware, not authentication, routing or a Rails response. An isolated `Cron::VerifyColdStartCacheJob#valid_entry?` also distinguished string keys from symbols, including a present `nil` value. No queue or database access.
- [ ] Full application boot still stops in `config/boot.rb:6` at the first `GIT` source in `Gemfile.lock`. Resolve already-installed, pinned sources without evaluating gemspecs or fetching dependencies. Keep missing installations, native extensions and unsupported Ruby separate in diagnostics. Direct loading of `UpdateCollectionPhotoCacheJob` also needs `Unsplash::Worker`; the predicate check is not Active Job execution.

## Resume here

For the runtime, grow the set of **executed** Rails entrypoints. Start with another helper per app, collect the first unsupported operation at its original source line, implement it in Blood and add a CRuby comparison before expanding again. Keep compile failures separate from behavioral differences, and include empty, Unicode and boundary inputs. No fallback to executing application methods in Ruby during native runs.

Turn the deterministic delayed-page replay into a Blood model with separate request/response actions, run ownership, last-update age, status and progress. Check that a response from an inactive run preserves both progress and heartbeat. Compare every modeled ordering to the PostgreSQL probe; do not assume a lock spans the provider request. Then test the analogous conversation-page path and check the guard against upstream retry and reconciliation specs before proposing a patch.

## Next increments and acceptance criteria

1. Expand the model boundary deliberately. Track mutable fields, generated methods, callbacks and validation guards. Differentially check newly supported transitions against Active Record. Continue to reject unresolved helpers, arbitrary lock bodies and missing guard inputs.
2. Add checked numeric domains and pre/postconditions for inventory and payment operations. Distinguish bounded input assumptions from exhaustive search of that domain. Include a negative-quantity counterexample and an overflow case.
3. Model persistence and interference separately. Explore two clients, stale reads, failed saves and transaction boundaries; compare witnesses against a disposable test database with the target adapter. Do not infer atomicity from Ruby method boundaries.
4. Generate project-specific Minitest/RSpec regressions from confirmed replays, with factories supplied by maintainers. Add machine-readable CI reports and viewer trace navigation. Track coverage of unsupported constructs as well as failures; never count a skipped action as proved.
