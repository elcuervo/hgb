# Rails

The default CRuby and optional JRuby backends build hybrid executables. Rails, Bundler, autoloading, gems and Active Record run on the selected VM. Blood can AOT-compile one typed service. Without `--native`, all application methods run on the VM.

## Blood only (experimental, incomplete boot)

```sh
GEM_HOME=/absolute/path/to/gems ./hgb rails path/to/app --runtime blood --trace
./hgb run path/to/entry.rb --runtime blood
```

This mode **interprets** a subset of Ruby in the Blood executable. It uses no Ruby, Prism, JVM or subprocess, and does not build a server or AOT-compile the app. It executes trusted source, starting at `config/environment.rb` for `rails`, and checks `Rails.application.initialized?` if the entry returns. `--trace` reports files, native libraries and [observed branch outcomes](compiler-inspection.md#is-a-path-impossible-or-just-unobserved) to stderr. Unsupported execution stops with a diagnostic and call stack; there is no VM fallback.

Try `./hgb run bench/programs/loop.rb --runtime blood` or `./hgb run bench/programs/arrays.rb --runtime blood`. After the first iteration, eligible `while` and `until` loops reuse decoded operations instead of parsing each statement again. Checked sums and modular recurrences can skip iterations while preserving the final counter and profile counts. Loops with calls or branches still use the ordinary evaluator.

Repeated sends can reuse a method lookup, including a miss. The interpreter checks the receiver class, dispatch kind and message, still enforces visibility, and invalidates cached lookups when methods or inheritance change. On the eighth call it can translate a fixed-argument method into reusable register instructions for arithmetic, comparisons, field and array reads, and simple returns. This skips parsing and local-name lookup, not execution. Unsupported methods keep using the evaluator; an arithmetic error does not replay the call.

The interpreter supports signed 64-bit integer division, remainder, bitwise operations and shifts, and mutable arrays with `Array.new`, `<<`, `push`, `pop`, `first`, `last`, indexed writes and compound updates. Integer overflow is a diagnostic, not promotion to a larger integer.

Pass script arguments after `--`: `./hgb run app.rb --runtime blood -- 42 'two words'`. The script can read `ARGV` and use `to_i` for decimal input. Profile-built scripts accept the same `-- ARGS...` syntax at execution time. Outside profiling, small pure additive recurrences can use the same checked table as native builds.

Point `GEM_HOME` or `GEM_PATH` at installed gems. The native `bundler/setup` reads installed `GEM` releases from `Gemfile.lock` and their RubyGems require paths. It does not run the Gemfile, install dependencies, handle git/path sources or load native extensions. `RUBYLIB` adds explicit source directories. `pathname`, `securerandom` and `thread` expose limited Blood implementations; the evaluator is single-threaded.

The Rails 8.1 fixture reaches I18n but **does not initialize Rails**. For a smaller working example, put `require "bundler/setup"`, `require "rails/version"` and `puts Rails.version` on separate lines in `version.rb` and run it with `--runtime blood` and `BUNDLE_GEMFILE` set to the app's absolute Gemfile path.

## Try a Rack request without starting Rails

Define `APP` in a Ruby entry file. Use `RUBYLIB` to load real middleware and pass `--get` after `--runtime blood`:

```ruby
class Endpoint
  def call(env)
    return [404, {}, []] if env["PATH_INFO"] != "/items"
    [200, {"content-type" => "text/plain"}, ["filter: ", env["QUERY_STRING"]]]
  end
end
APP = Endpoint.new
```

```sh
./hgb run endpoint.rb --runtime blood --trace --get '/items?featured'
```

The interpreter calls `APP.call` once with a fresh request hash and writes the status, headers and joined body as JSON. No socket, server, Rack gem, authentication or database is provided. This is a GET probe, not the entire Rack protocol: localhost, raw path and query, string headers, and an array of text chunks. App `puts` output still goes to stdout; keep it separate from parsed responses. Unsupported response shapes fail rather than returning a successful empty response.

An endpoint can also be a multiline `APP = lambda do |env|` with fixed positional parameters. Lambdas share captured locals and enforce argument counts. `require 'rack'` can register lazy constants with `autoload`. A read loads the feature from the same paths as `require`; `autoload?` and `defined?` can inspect a pending constant without loading it. To compare a GET through the actual `Rack::NullLogger` middleware and a lambda with CRuby, use the [testbed gems](../../bench/README.md#project-compatibility-and-speed):

```sh
ruby --disable-gems test/rails/rack.rb ./hgb "$GEM_HOME/gems/rack-3.2.9/lib" bench/projects/Gemfile
```

The test also runs `Rack::MockRequest` through a second endpoint with path captures, nested query parameters, case-insensitive headers and a multi-chunk body. To run all 105 GETs from the project testbed without a Ruby executable on `PATH`:

```sh
BUNDLE_GEMFILE="$PWD/bench/projects/Gemfile" PATH='' ./hgb run bench/projects/rack_app.rb --runtime blood
RACK_ENV=test BUNDLE_GEMFILE="$PWD/bench/projects/Gemfile" PATH='' ./hgb run bench/projects/sinatra_app.rb --runtime blood
```

The interpreter loads Rack's request, response, mock and header classes from the installed gem. For verified Rack 3.2.9 sources it can run common `MockRequest` GET/HEAD operations, request parameters and buffered responses directly in Blood. The application still runs for every request. `--trace` runs the Ruby methods instead and lists the separate built-ins for `Rack::Utils`, `Rack::QueryParser`, URI, StringIO and time. This is not full Rack compatibility: multipart parsing, cookie handling and arbitrary regular expressions are outside the tested GET path.

For Sinatra 4.2.2, use `RACK_ENV=test` with `APP_ENV` unset. The Blood adapter loads selected methods from `sinatra/base` instead of booting the whole gem. It supports in-process modular `get` routes with literal and `:name` segments, query parameters, text bodies and `halt`. It does not provide a server, template engines, sessions or the full middleware and protection stack. Use only with trusted test requests.

For the Hanami 3.1.0 testbed, start in the application directory with the locked gems installed:

```sh
hgb="$PWD/hgb"
(cd bench/projects/hanami && HANAMI_ENV=test BUNDLE_GEMFILE="$PWD/../Gemfile" PATH='' "$hgb" run main.rb --runtime blood --trace)
```

Blood loads `config/app.rb`, `config/routes.rb` and `app/actions/` for modular GET routes with dotted action names. The test adapter runs selected Hanami methods, including the action lifecycle, without the full container, providers, middleware or template engines. Use only with trusted in-process requests.

## Offline native regions

```sh
./hgb run app.rb --runtime blood --profile-out profile.json
./hgb run app.rb --runtime blood --profile-in profile.json -o app
./app --trace
```

Training executes the program and records body source, receiver identities, argument shapes, calls and loop back-edges. Treat the profile as private source code. Build in `nix develop` or set `HGB_RUNTIME_SRC` to the matching trusted `src` directory. The release executable reloads the original absolute entry path. Repeated pure integer methods and those with observed loops can use native workers, including checked integer division and `n.times do` loops without block parameters. Changed code and other argument shapes stay interpreted; arithmetic failures do not replay the call.

A worker can also convert string arguments with `Integer(value, 10, exception: false)`, return `nil` unless each result passes `&.between?` with nonnegative integer bounds, and return `helper(...).to_s`. The helper is looked up on the live receiver, so overrides still apply. Other argument shapes or unsupported statements use the interpreter.

Native dispatch is selected by Ruby syntax and observed argument types, not by method or library name. Workers support positional defaults, `*args`, required and optional keywords, and `&block` forwarding. Calls bind the current arguments and evaluate missing defaults once. Multiline closures and single-expression brace blocks can read and update live outer locals. `return` exits an explicit lambda; a nonlocal `return` from a literal block is rejected.

Methods and `begin` blocks covering the whole body can combine ordered `rescue` clauses, `else` and `ensure`. The first matching clause handles a Ruby raise (`RuntimeError`) or a missing feature (`LoadError`). `else` runs only on normal completion; cleanup also runs on early return or failure. Unsupported exception classes and syntax are diagnostics, not Ruby raises. Unsupported native bodies stay interpreted.

After Ruby lookup, dispatch workers can serve fresh instances of the recorded class. They use the current receiver, field values and block, so method redefinitions still apply. Run `HGB_NATIVE_STATS=1 ./app` to report `HGB_NATIVE_CALLS=VERSION COUNT` on stderr. Counts include native dispatch entries that exit via `throw`. Match the version to `definitions[].version` in the profile. Unlike `--trace`, this keeps the optimized Rack path enabled.

## JRuby (without CRuby)

Use `--runtime jruby` with a JRuby 10.1 distribution, JDK 21, `blood` and a C compiler. Set `JAVA_HOME` and put `jruby` on `PATH` or set `HGB_JRUBY` to its executable. Use a trusted JRuby-compatible bundle: for SQLite on Rails 8.1 the integration test uses `activerecord-jdbcsqlite3-adapter` 81.0.pre1, not the CRuby `sqlite3` extension.

```sh
./hgb rails path/to/app --runtime jruby --native app/services/pricing.rb -o ./ledger
./ledger
./ledger runner 'p [RUBY_ENGINE, Pricing.method(:total).owner]'
./ledger server -b 127.0.0.1
```

The builder runs JRuby, not CRuby. The executable loads `libjvm` in-process and registers the compiled Blood methods via JNI. It still needs the JDK, JRuby distribution and application bundle at their build locations. There is no fallback to CRuby. This is not an all-Blood implementation of Rails.

## With CRuby (default)

Use a trusted application with its bundle installed. Put `blood`, a C compiler and the app's Ruby (3.4+ with development headers and shared `libruby`) on `PATH`. Set `HGB_APP_RUBY` to the absolute Ruby executable if the compiler shell has a different version. Use the same gem environment when running the saved host.

```sh
RAILS_ENV=test ./hgb rails path/to/app
./hgb rails path/to/app -- runner 'puts Rails.version'
./hgb rails path/to/app --native app/services/pricing.rb -o ./ledger
./ledger server -b 127.0.0.1
```

With no Rails command the host initializes `config/environment.rb` and exits. Arguments after `--` or passed to a saved host go to the app's `bin/rails`. The executable records the absolute app path; it does not bundle the app, gems, database or Ruby library.

## Compiling a service on either runtime

Example `app/services/pricing.rb`:

```ruby
class Pricing
  #: (Integer, Integer, bool) -> Integer
  def self.total(price, quantity, waived)
    return 0 if waived
    price * quantity
  end
end
```

Use a single top-level class or module with only signed, multiline `def self.name(...)` methods. Parameters and results must be `Integer` (signed 64-bit) or `bool`; use the compiler's scalar subset. The Rails preparation hook binds the compiled methods after autoloading. Check dispatch with `./ledger runner 'p Pricing.method(:total).owner'` (`HgbNative`). Rebuild after changing the service; a source checksum mismatch stops preparation. Do not rely on native dispatch in earlier initializers.

`jruby test/external/rails_boot.rb ./hgb` and `ruby test/external/rails_boot.rb ./hgb` generate isolated apps, lock installed gems locally and compare database-backed responses with the same engine's ordinary `bin/rails`. Install Rails 8.1.4.1 and Puma, plus `tzinfo-data` and the JDBC adapter on JRuby, or `sqlite3`, `image_processing` 1.x and `debug` on CRuby.

For a pure scalar native service, `HgbNative::Batch.total([[125, 3, false], [150, 2, true]])` calls the compiled method over rows and returns `[375, 0]`. This is opt-in; the scalar method remains available. `RAILS_ENV=test ./ledger-host runner "$PWD/bench/harnesses/rails_batch.rb"` compares Ruby, scalar native and batch calls, including conversion and SQLite request timings.

## Find bugs and compare revisions

```sh
hgb verify app --bugs
hgb verify app --bugs --runtime blood --json
hgb verify lib --bugs --json
hgb verify app --bugs --against ../previous/app --html > review.html
hgb --proof math.rb --bugs
```

`verify --bugs` reads one file or a directory. A Rails root selects `app/`; scan `lib/` separately. The default reader uses Prism. `--proof FILE.rb --bugs` uses the compiler parser on the AOT subset before constant folding. Neither command runs the application by default. This is a diagnostic pass, not an AOT type check or an automatic rewrite.

Use `--runtime blood` for a static scan with no Ruby installation, Prism, or application dependencies. This mode reads method definitions inside classes, modules and `class << self`, even in files the AOT compiler cannot compile. It checks integer guards, `uniq` before `group_by`, exceptions hidden by `ensure` before a fallback write, expiring worker claims, equal-sized ID lists and missing `split` endpoints. `--json`, `--html` and `--against` work in this mode. `--replay` requires Ruby and cannot be combined with it.

The Blood reader projects a subset of Ruby, not a syntax or compatibility check. Inspect `skipped` for unsupported files and partial bodies. For a partial expression, the first location identifies the method or handler; the second points to the first unsupported expression (line and byte column). A missing finding, especially across partially analyzed revisions, does not establish safety.

The reader follows interpolated expressions in order, tracks ordinary parallel assignments and indexed writes, and checks `case`/`when` branches without evaluating the subject twice. For example, after `when nil, false then return`, the same local cannot be nil in `else`. It does not assume a custom `===` means equality. Forwarded arguments and unknown destructuring results carry no specific value.

`packed-boolean` explains why `@ok = false, @id = value` assigns `value` to `@id`, then `[false, value]` to `@ok`. The array is truthy even if `value` is nil. Use separate statements if `@ok` should be a boolean. The reader also follows the right-hand side of namespaced constant assignments with literal owners.

Class-body `get`, `post`, `put`, `patch`, `delete` and `rescue_from` blocks are checked in isolation, including inside grouped routes. Labels such as `<put block>` identify registrations, not methods or confirmed request paths. Recognized declaration blocks such as `helpers` and `class_methods` get separate scopes. In a mixed block, the reader checks nested method bodies separately from the surrounding statements. It does not assume a callback runs or installs a method on the enclosing class. Pattern matching, once-only regexp interpolation and arbitrary metaprogramming may still be partial; use the default reader for wider syntax coverage.

When scanning `app/`, the Blood reader also checks the sibling `db/schema.rb` without executing it. `unique-index` requires all columns of a literal, unconditional unique index to be non-null and present in the lookup. It assumes the schema is current and the model or association maps to the table by convention. Partial, expression and nullable indexes do not establish this proof; a remaining race warning does not mean the database lacks protection.

The Blood reader can also follow literal constant paths under sibling `lib/` for builders, context exits, batch dispatch, key generators and wrappers that return a query result. For a flag guarding an insert it can read `config/initializers/constants.rb` and a referenced `config/<provider>.rb` to check the declared default. A nearer constant with the same name blocks the proof. It does not read deployed settings. These files share an 8 MiB budget and supply evidence, not extra analysis targets. There is no autoloading or Ruby execution.

For `find_or_create_by`, a missing proof of uniqueness is **not** enough to report a duplicate. The Blood reader checks the two proposed rows against the keys of a literal table. It can follow `create_with`, unambiguous `has_many` declarations and explicit table names. A fresh owner can separate the association keys. An unrelated unique column need not prevent a duplicate if the two inserts can give it distinct values. Check the table mapping and the column assumptions in `evidence`. The model assumes valid attributes and successful READ COMMITTED inserts without extra serialization, constraints or callbacks.

A `stale-write` witness can also show two workers passing `return if status.present?` on separate copies of the same row. After one writes a nonblank status, the other acts on a stale decision. That does not by itself mean the final values differ.

`row-count-guard` flags a relation's `update_all` or `delete_all` used as a boolean. Even zero is truthy. For an idempotent action, a zero count may be success; use `positive?` only if a match is required. `unreachable-default` identifies `||` after calls that normally return truthy values. `unchanged-array` checks for a call on the nil result of an unchanged `reject!`, `compact!` or similar operation.

`missing-id` follows an empty `first` or `last` through `&.` and `.to_i` into a write. Guard the missing record before conversion. `create-only` checks a separate question: should `create_with(...).find_or_create_by(...)` refresh the selected ID when a row already exists? Insertion defaults do not update a matching row.

For `find_by(id: ids.first).title`, `nil-lookup` can show an empty-list counterexample: `first` returns nil and a non-null primary key cannot match it. Guarding the list alone still leaves a possible lookup miss for a stale ID. Guard the returned record or use `&.` if a missing value is acceptable.

A nil counterexample can start at a collection response rather than a method argument. For example, `[0, 0]` for `items.find { ... } || items.detect { ... }` means **both** searches see empty collections. Neither predicate runs, and the helper returns nil. If the second search has an unknown fallback, the lead stays a review. A literal `case` without `else` can instead report an argument that misses every arm.

For a batched job, the trace can link a literal tag at `perform_later` to the `case` arm selected after `reduce` forwards the tuple to `perform_now`. If every listed producer selects an ordinary Active Record `find`, a missing row raises instead of returning nil. This proof covers only those paths and assumes serialization and delivery preserve the tuple. A direct call or an older queued payload can still miss every arm. A dynamic tag, reordered tuple or unknown mapper leaves the dispatch under review.

`masked-fallback` can inject an `IOError` before a fresh local receives a search result. If `ensure` returns nil on that path, `||` selects the fallback instead of propagating the error. This does not mean the fallback write commits. For `open(...).read`, the empty-stream witness checks whether the handle is explicitly closed, not whether it holds a file descriptor after garbage collection.

For batched database work, the Blood reader follows a `Range#step` helper that sums a block's counts. If it yields `low, low + width` to a literal SQL `BETWEEN ? AND ?`, two adjacent batches can count their shared endpoint twice. `batch-overlap` gives the three bounds. `batch-distinct` asks whether one selected value can occur in different batches even when the ranges are disjoint. `batch-result` follows integer IDs through a class method that returns `each` or `each_with_index` after `update_all`: a nonempty array of integers passes `any?` even if zero rows matched. These checks model ordinary Ruby and Active Record behavior, not live data.

Open the offline HTML report to search by file or method, filter by evidence or revision and step through the trace. **REVIEW** is a lead, **PROVED** excludes an alternative under the stated assumptions, and **COUNTEREXAMPLE** gives a witness in a model, not necessarily a reachable application input. **REPRODUCED** means an isolated Ruby method or source projection exhibited the behavior, not that a live request did. JSON `inputs` are the operands or IDs described by the finding, not necessarily arguments to the original method.

For example, change `return 0 if x <= 3` to `return 0 if x < 3` before `8 / (x - 3)`. `--against` can find `x = 3` even though the division did not change. It compares findings by relative file (ignored for two individual files), scope, method, kind and evidence, keeping repeated occurrences. It also explores matching small scalar methods with the same integer arguments in both revisions: up to two parameters and 15 candidate values drawn from zero, ±1 and literal boundaries. `added`, `removed` and `unchanged` refer to reported facts; an absent witness is not a proof of equivalence or a fix. A failed input scan prevents comparison.

Add `--replay` **only for trusted checkouts on both sides**. It runs a separate CRuby process in a private directory, not a sandbox. It tries supported isolated method bodies and tuple selector blocks without requiring the file or loading its initializers. `evidence` distinguishes actual source replay from reduced models (e.g. an empty split, a missing ID, or two writes from one snapshot). A model-only replay never promotes a finding to **REPRODUCED**. Some leads have no replay. Exit 2 indicates invalid input, incomplete processing or failed replay, not a count of bugs. Inspect `skipped` for opaque syntax, even on exit 0.

Prism follows embedded expressions in interpolated strings, symbols and regexps, short-circuit instance assignments, argument forwarding, splats, `case`/`when` and supported parallel assignments. A splat can change an array's length. A forwarded call can have unknown effects. Recognizing the syntax does not establish a callee's behavior or mean that the native compiler can execute the method.

What the analysis assumes:

- Local assignments create new versions. Simultaneous tests, early exits, signed integer bounds and fixed array sizes can exclude a branch or expose a zero divisor or invalid index. Built-in operators are assumed; negative Ruby indices count from the end. Mutable aliases, calls, loops and opaque expressions can invalidate facts.
- Unique calls in the same lexical scope can propagate nil, exceptional exits and mutations through helpers, including `ensure` returns hiding errors before a write. Dynamic dispatch, inheritance and callbacks are not resolved in general.
- Equal collection sizes do not imply equal members or unique IDs. The ID model looks for small witnesses with distinct existing IDs `1..N`, up to eight rows. Check actual input validation, ordering and database constraints.
- Dead stores concern the assigned value, not the effects of computing it. For repeated `split` or `fetch`, a proof compares contents or the selected entry on normal return under the stated String or Hash contract. It does not prove that sharing an object preserves identity, mutations or callbacks.
- Resource reviews consider normal, early and exceptional exits. Check ownership transfers and cleanup contracts. Database schedules assume ordinary Active Record behavior and the indicated isolation/locking rules. A transaction alone need not serialize reads. Verify unique indexes, optimistic locking and surrounding serialization before acting.
- `--bugs` checks whether two tuples from different groups can share a `uniq` key. For snapshot and lease writes it checks the sequence of reads, expiry and writes against the two-worker model. These are counterexamples only in that model; `--flow` still lists the sites for review.
- On a Rails root or its `app/` directory, hgb reads the sibling `db/schema.rb` without running it. A `unique-index` result excludes duplicate commits only for the stated table mapping, an unchanged key and a current schema. It does not exclude a uniqueness exception. Partial, expression, nullable and incomplete keys do not discharge the warning. Custom table mappings and callbacks require review.
- For CSV 3.3, returning a reader transfers responsibility for closing its stream. A batch exposing that reader can transfer it too. `CSV.parse` without a block closes the stream after reading. With a block, an empty stream skips every row, including cleanup inside the block. Draining an enumerator does not imply a close. An unknown wrapper does not establish ownership.
- A failure while evaluating a later keyword can prevent a consumer from ever receiving an already-open file. A failed read, write or copy can skip the next `close`. Look for the exact failure and its preconditions in the trace. An opaque getter or custom `copy_to` doesn't establish an I/O failure. Use a block or `ensure` when the caller owns cleanup.
- A `find` that constructs a query object need not return nil on an empty search; `first` on the resulting collection still can.
- Nil reviews follow successful safe-navigation chains and local repairs on the missing-record path. In a class directly including `Interactor`, `context.fail!` is assumed to raise `Interactor::Failure`; an unrelated `fail!` or a local variable called `context` does not get that contract.
- For a declared copy of `Interactor`, a `before` check can protect a memoized lookup if failure aborts the operation. This only covers calls through the hook, not direct method calls. A custom context exit needs a visible raising definition.
- A repeated check needs stable inputs. An unsaved record, in contrast, can lack a required attribute or have an empty delegated collection before validation. When an intervening call has no known return contract, a trace can establish a nil argument while leaving the later dispatch in `REVIEW`.
- A proof that a later nil dispatch is impossible may point to an **earlier failure**. If a predicate immediately reads `row.status`, a nil row cannot reach either branch of `if ready?(row)`. Guard the lookup before that predicate, not just inside the branches.
- For `@value ||= load_value(...)`, `nil-cache` groups uses at the getter. A nil result is retried. A truthy result is cached, so `return unless value` can exclude nil on an immediately following `value.title` without an intervening call or write. A proof for the group requires every listed use to be protected.
- A nested cache witness needs a known `Hash` receiver and literal key to inject a stored nil at `fetch`. A hit skips the block. An unknown cache wrapper doesn't establish that such a hit is possible. An empty array at a known key also differs from a missing key.
- Check `proof_scope` in JSON. `cache-miss` covers the initializer on a successful miss, not previously stored values. `guarded-entries` covers the listed callers, not a direct call. `hooked-entry` excludes an unchanged empty response, not a nonempty collection with no match. `organizer` can exclude a missing field without excluding a missing key inside it.
- `rescued-callers` means a nil dispatch can still raise locally. The listed callers catch `NoMethodError` and return a literal fallback. Check whether that fallback hides a failure you need to see.
- `fixed-dispatch-key` excludes a lookup miss racing a hit on the same frozen table. It does not exclude a stale worker overwriting completion after a database row changes. `declared-default` covers only the declared setting, not overrides in production.
- A changed-row witness needs a possible shared key for `intersect?` and a row that satisfies the lookup. Under exact equality, `find_by(code: job.code)` cannot return a row with a different code. A missing row is still possible.
- An earlier callback can reach a reader through an included module. Competing module definitions block the proof. A query inside a block is not itself evidence that a caller received the results: `[].tap { rows.pluck(:id) }` still returns `[]`.
- `conditional-ownership` distinguishes failure before opening a stream from returning without closing it after a successful open. **Proved does not mean safe.** Check the runtime API and scope cleanup around the open.
- For repeated lookups, read `PROVED` as narrowly as the trace states. With an unchanged empty result, `pair(item.name, item.code)` fails at `.name`, not `.code`. On a single snapshot, an `exists?` guard can exclude a missing `first` after an order-only scope. A second query after a concurrent delete need not see the same rows.
- An unsaved record can send `cover?` to an unset date range even if the database requires that column. Check the flag value in the trace and whether the method can run before validation.
- A comparison helper can return `false` as well as `nil`. `false-comparison` checks a class argument that passes the type test but fails the strict subclass test. Neither result can be compared numerically with `<=`.
- An empty parameter Hash can miss every literal `case` arm, including through an instance-variable default. A later comparison cannot guard a send that Ruby evaluates first. These examples assume no upstream requirement for the missing key.
- A second check of a shared class flag may see a different value. The two-worker witness requires a resolved reader and setter in a singleton mixin. `[0, 1]` means one worker passes the first check while the flag is false and another changes it to true before the helper checks again. A setting fixed at boot excludes this schedule.

## Trace a local value without booting Rails

```sh
./hgb --proof app/workers/import_job.rb --flow
./hgb --proof app/workers/import_job.rb --flow --dot | dot -Tsvg > import.svg
./hgb verify path/to/app --flow --json
```

`--proof PATH --flow` and `verify PATH --flow` share a Blood model. Prism reads a file, a source directory, or `app/**/*.rb` under a Rails root. No application code runs. This is not an AOT type check. **Impossible** lists excluded outcomes and cites a guard when all paths agree on its line. JSON uses `guard: 0` when there is no single source line. In Graphviz, dashed edges are excluded, coral marks proofs and gold marks review sites. A **REVIEW** is a lead, not a proven bug or speedup:

- **Overlapping writes** shows a possible ordering for two workers on one row, with a source line for each step. `row.update(total: row.total + delta)` can lose an increment if both workers read the same snapshot. Check the caller for serialization or optimistic locking. Prefer an atomic database increment for a plain counter; if a threshold controls a side effect, protect that decision too.
- A timed claim made under `with_lock` can expire before the original worker finishes. The model compares a later completion with a late rescue write after the row is reclaimed. Check for an ownership token in the **settlement** update, not just a lock during acquisition.
- A `find_by` miss, a block `find`/`detect` with no fallback, or `split(...).first`/`.last` can produce a nil receiver. For example, `"/".split("/").last.delete("@")` calls `delete` on nil. Check input constraints and whether the receiver handles nil. Reviews assume ordinary Ruby and Active Record dispatch. They respect Active Support's `blank?` and `present?` guards, but these predicates remain opaque for proofs.
- A `return` in `ensure` can hide an exception. If the return expression completes, the caller receives that value instead of the pending error. Check that a failed lookup cannot trigger the same fallback as a successful lookup with no matches.
- A constant lookup uses an iterator parameter. Check query logs before batching; preserve ordering, missing-record behavior, callbacks and locking.
- `uniq` before `group_by` can lose a group. For example, `rows.uniq { |r| r[1] }.group_by { |id, _| id }` drops the second row of `[[1, 7], [2, 7]]`. Include `r[0]` in a compound key if uniqueness is per ID. The tuple check assumes ordinary arrays, hashes and stable scalar keys, not custom dispatch or equality. It compares literal-index key projections to a whole positional group field (zero-based); it cannot infer business rules or whether two such rows share a batch.

JSON `writes` entries include `kind`, `field`, `verdict` and an ordered `trace`. Counter checks assume two successful unit increments from zero. They recognize direct keyword updates, assignment followed by `save`, and the two-argument Active Record `increment_counter` (modeled as atomic). Lease checks require a same-scope claim helper returning the locked row, a `>` or `>=` timestamp guard against `.ago`, and distinct completion and rescue writes clearing that timestamp. A strict guard permits replacement at the cutoff; an inclusive guard requires waiting past it. The model does not establish that workers overlap in production, that the methods dispatch to Active Record, or that database constraints, callbacks or surrounding code allow the trace. Absence of a match is not a safety result.

**PROVED** excludes an outcome in the stated model. In a guard projection each local starts as `nil`, `false` or truthy. An assignment resets that knowledge; calls may return arbitrary values. Blood explores both sides of unknown tests, respects short circuiting and early returns, and assumes standard `!` and `nil?`, no reflective local writes and no nonlocal re-entry. `&.` skips only `nil`, not `false`. A non-nil receiver need not have the requested method. Results do not establish runtime reachability, database invariants or general interprocedural behavior.

Guard checks select explicit method bodies with local guards, safe navigation or lookup assignments. A lookup assigned to a block-local variable is checked within one invocation of that block; captured variables and effects across iterations are not modeled. Unsupported local writes and control flow are reported as skipped, not proved. Direct receiver chains and returns in `ensure` are structural reviews, not reachability checks. They can appear even in skipped methods, like write and iterator checks. The `ensure` check does not follow returns through nested blocks or lambdas. Exit 2 indicates input errors, incomplete exploration or no analyzable sites; otherwise exit 0 covers only reported sites. Use `--json` or `--dot`, not both.

## Check worker calls before boot

```sh
./hgb verify path/to/app --workers --json
./hgb verify path/to/app --workers --worker-base MyApp::Worker \
  --queues config/queues/redis --iteration-module Iterable
```

The CRuby/Prism frontend reads `app/**/*.rb` (or the supplied source directory); it does not load the application, evaluate the Gemfile, or enqueue jobs. Blood checks direct constant calls to `perform_later` and `perform_now` against `perform` on direct subclasses of `ActiveJob::Base`, `ApplicationJob` and any additional `--worker-base`. Errors include the call and definition locations. `--queues` checks literal `queue_as` names against the supplied Sidekiq YAML directory, including weighted entries. Do not use it for queues served by another registry. `--iteration-module` opts in to the fixed `build_enumerator(args..., cursor:)` / `each_iteration(item, args...)` contract for the named mixin.

Exit 1 means a definite mismatch under those conventions; 2 means an unknown signature, dynamic arguments, unreadable configuration or no matching jobs. Exit 0 covers only the reported checks. `outside` counts constant calls outside selected job classes. The check assumes normal Active Job forwarding and lexical constant lookup; it cannot verify runtime overrides, dynamic dispatch, autoloading, job serialization or service availability.

## Verify a Rails lifecycle

`hgb verify` reads a Rails root, a model directory, or one Ruby file with Prism. It does not boot Rails, run the target code or connect to a database. Unlike AOT compilation, this path requires CRuby with Prism (provided by Nix). Use a rule on the command line to leave an existing project untouched:

```sh
nix run . -- verify /path/to/chatwoot --terminal Conversation.status=resolved --actions toggle_status
nix run . -- verify /path/to/chatwoot --forbid Conversation.status=snoozed --actions toggle_status --json
```

Alternatively, put rules directly above an `enum` and run `hgb verify app/models`:

```ruby
class Order < ApplicationRecord
  # @terminal cancelled
  # @actions cancel!, ship!
  enum :status, { pending: 0, cancelled: 1, shipped: 2 }, default: :pending

  def cancel!
    update!(status: :cancelled) unless shipped?
  end

  def ship!
    shipped! if pending?
  end
end
```

`terminal` checks that a reachable label cannot be left; `forbid` checks that a label is never reached, even initially. Start from `--initial label` (inline `# @initial label`), the enum default, or the conventional table's literal `db/schema.rb` default, in that order. Supply an explicit initial state for custom inflections or creation logic. Without a CLI rule only annotated enums are checked; if none are annotated, the command lists discovered enums and exits 2.

**Scope:** Blood exhaustively explores sequences of the listed zero-argument instance methods on one enum, observing the in-memory label at method boundaries. The extractor understands literal mappings, enum predicates and bang writes, simple conditional branches and returns, assignments, `update`/`update!` of the enum (optionally with `*_at: Time.current` timestamps), and `save`/`save!`. It assumes standard Rails attribute methods and successful writes. Callbacks, validation failures, other methods, direct external writes and concurrency are outside this model. A counterexample disproves the stated rule in the model, not necessarily an application requirement.

Exit `0` means all selected rules were proved, `1` means at least one was violated, and `2` means inconclusive or invalid input. Unsupported operations in selected actions and unreachable terminal labels do not pass. `--json` includes the action sequence and source lines for replay. See [the verification plan](../plans/rails-verification.md) for an isolated Active Record replay and model limits.

For guards that read extra attributes, use `--inputs` with fixed strings or `null`. For example, check whether a legacy Chatwoot import can be abandoned just before the fifteen-minute threshold:

```sh
./hgb verify build/chatwoot --actions 'abandon!' --initial processing \
  --forbid DataImport.status=abandoned --serialized --age 899 \
  --inputs '{"data_type":"contacts","source_provider":null}'
```

`--age` is the initial age of `updated_at` in seconds. Time stays frozen; a persisted enum change resets the age to zero. At 900 seconds the same rule is violated, as intended by Chatwoot. Each invocation checks one input partition, not all possible values. Inputs are printed in the report; do not supply secrets.

`--serialized` explicitly assumes a clean record, successful persistence and no interference. It permits a method consisting of a single `with_lock` block with an optional trailing `reload`. Simple single-expression predicate helpers, literal string membership, equality, `blank?` and comparisons with duration constants are supported. This does not prove correctness under concurrent access or failed writes.
