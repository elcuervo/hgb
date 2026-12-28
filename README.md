# hgb

A small ahead-of-time Ruby compiler written in [Blood](https://github.com/anomalyco/blood). It parses Ruby, infers one concrete signature per method, emits Blood source and uses `blood build` to produce a standalone native executable. No Ruby interpreter is needed.

## Try it

```sh
nix run . -- examples/fib.rb -o fib
./fib
```

This prints `0`, `1`, `55` and `6765` on separate lines. To inspect the generated Blood instead of building an executable, omit `-o`:

```sh
nix run . -- examples/fib.rb
```

`hgb FILE.rb -o PATH` builds in a temporary Blood package, separate from the project. Without `-o`, stdout contains only the generated source. Syntax and type errors go to stderr with the Ruby line and byte column.

Native builds reuse a finished executable when the generated Blood, build flags and toolchain match. This also applies to `run` and `--diff`; project linking, type checks and comparisons still run. First builds still use full release optimization and LTO. Set `HGB_CACHE=0` to force a fresh build, or delete `${XDG_CACHE_HOME:-$HOME/.cache}/hgb` to clear the cache. Use a private cache directory: entries contain compiled program data.

## Inspect or isolate an optimization

```sh
./hgb --inspect bench/arrays.rb --optimizations
./hgb bench/arrays.rb --passes none -o baseline
./hgb bench/arrays.rb --passes reserve,bounds,forward -o optimized
./hgb --diff bench/arrays.rb --bisect build/repro
```

`--passes` takes `all` (default), `none`, or a comma-separated subset of `reserve`, `bounds`, `forward`, `remainder`, `recursion`, `values`, `local`, `reduction`, `arena`. `recursion` tabulates small proven domains of additive recurrences and caches recursive visitors when neither their receiver nor their arguments can change. `reduction` can reuse a nonnegative sum over an immutable linked chain when the same head is traversed again. `values` passes immutable scalar objects by value. `forward` can combine a hash deletion and matching reinsertion into one order-preserving operation. `local` keeps unaliased lookup keys out of the buffer pool, reuses owned string accumulators and reclaims non-escaping filled or split arrays at scope exit. `arena` reuses storage for isolated object graphs on loop re-entry when no previous handle can be read. `reduction` handles array drains, unobserved array elements, checked monotone or periodic sums, and guarded reuse of idempotent scans and invariant scalar calls. Literal folding and immediate `Array.new` consumers are independent of these switches. `--limit N` enables the first N eligible decisions in emission order. Inspection includes the source token, decision ID, assumptions and rejection reasons. Its bounded alias model is separate from the actual program.

`--diff FILE [--bisect NEW_DIRECTORY] [-- ARGS...]` compares one snapshot with CRuby. A mismatch saves the snapshot, invocation and decision log when bisection is requested. If the zero-pass baseline agrees, bisection identifies adjacent passing and failing prefixes. Rerun those limits to confirm: nondeterminism or interacting passes can produce multiple boundaries. Use only trusted, deterministic, side-effect-free inputs; generated executables can be run more than once. See [the optimization plan](OPTIMIZATION_PLAN.md).

## WebAssembly and libraries

```sh
./hgb bench/puts.rb --target wasi -o print.wasm
./hgb bench/loop.rb --target wasm -o loop.wasm
./hgb bench/loop.rb --target cdylib -o libloop.dylib
```

WASI Preview 1 runs the program's top level. The other targets export top-level methods (Integer and bool signatures, no array pool); calls at the top level constrain inference but are not run. All three reject `ARGV`. Use `BLOOD_CC` and `BLOOD_WASM_LD` for a wasm-capable Clang and wasm-ld outside the Nix toolchain. Each target writes `OUTPUT.json` describing the public ABI and trap protocol.

```js
import { readFileSync } from 'node:fs';
import { instantiate } from './loop.wasm.mjs';
const api = instantiate(readFileSync('loop.wasm'));
console.log(api.advance(4000000n)); // 111912599n
```

The JS binding takes BigInt or boolean, discards a trapped instance and rethrows without retrying the call. Include `libloop.dylib.h` from C and check the return code of `hgbCall_advance(4000000, &result)` before reading the `int64_t` result. Use `.so` on Linux. `node --no-warnings bench/targets.mjs ./hgb` measures build, startup and calls separately.

## Run a Ruby project

```sh
nix develop
blood build hgb.main -o hgb
./hgb run path/to/project --check
./hgb run path/to/project -- inbox archive
./hgb run path/to/project --diff -- inbox archive
./hgb run path/to/project -o build/my-program
./build/my-program inbox archive
```

Pass a directory with `main.rb` or an explicit entry file. The project linker uses Ruby and Prism at compile time, never `require` or `eval` on the application. It follows literal `require_relative` directives, links reachable top-level methods, `include`d module helpers and `def self.method` calls, then compiles the linked program with Blood. The resulting executable needs neither Ruby nor the project files. `--check` stops before code generation. `--diff` **executes the original project under CRuby** and compares both streams and successful exits with the native build. Use only trusted, unchanged files.

Keep directives and definitions before executable statements. Dependencies may declare methods, simple modules and classes without inheritance, but may not run top-level code. Use multiline method definitions with positional parameters. Uncalled bodies aren't compiled. Dynamic loading, gems, Rails autoloading, Active Record and booting a Rails server are not supported. Diagnostics identify the original file and line; columns refer to the linked expression.

To run real Rails code without booting the framework, put this entry next to a Chatwoot checkout named `chatwoot`:

```ruby
require_relative 'chatwoot/app/helpers/cache_keys_helper'
include CacheKeysHelper
puts get_prefixed_cache_key(42, ARGV[0])
```

Run `./hgb run main.rb -- inbox` to print `idb-cache-key-account-42-inbox`. `ruby --disable-gems test/project.rb ./hgb build/chatwoot build/fizzy` compares the actual helpers and model namespaces in both pinned checkouts with CRuby.

For RubyBench, `HGB_HARNESS=once ./hgb run path/to/benchmarks/loops-times.rb --diff` predefines `run_benchmark` to yield once on both sides, retaining the program's own result checks. This opt-in supports static loader guards and simple entry-point instance variables. It does not run RubyBench's timing or reporting infrastructure.

## Boot a Rails application

The default CRuby and optional JRuby backends build hybrid executables. Rails, Bundler, autoloading, gems and Active Record run on the selected VM. Blood can AOT-compile one typed service. Without `--native`, all application methods run on the VM.

### Blood only (experimental, incomplete boot)

```sh
GEM_HOME=/absolute/path/to/gems ./hgb rails path/to/app --runtime blood --trace
./hgb run path/to/entry.rb --runtime blood
```

This mode **interprets** a subset of Ruby in the Blood executable. It uses no Ruby, Prism, JVM or subprocess, and does not build a server or AOT-compile the app. It executes trusted source, starting at `config/environment.rb` for `rails`, and checks `Rails.application.initialized?` if the entry returns. `--trace` reports files and native libraries to stderr. Unsupported execution stops with a diagnostic and call stack; there is no VM fallback.

Try `./hgb run bench/loop.rb --runtime blood` or `./hgb run bench/arrays.rb --runtime blood`. After the first iteration, eligible `while` and `until` loops reuse decoded operations instead of parsing each statement again. Checked sums and modular recurrences can skip iterations while preserving the final counter and profile counts. Loops with calls or branches still use the ordinary evaluator.

The interpreter supports signed 64-bit integer division, remainder, bitwise operations and shifts, and mutable arrays with `Array.new`, `<<`, `push`, `pop`, `first`, `last`, indexed writes and compound updates. Integer overflow is a diagnostic, not promotion to a larger integer.

Pass script arguments after `--`: `./hgb run app.rb --runtime blood -- 42 'two words'`. The script can read `ARGV` and use `to_i` for decimal input. Profile-built scripts accept the same `-- ARGS...` syntax at execution time. Outside profiling, small pure additive recurrences can use the same checked table as native builds.

Point `GEM_HOME` or `GEM_PATH` at installed gems. The native `bundler/setup` reads installed `GEM` releases from `Gemfile.lock` and their RubyGems require paths. It does not run the Gemfile, install dependencies, handle git/path sources or load native extensions. `RUBYLIB` adds explicit source directories. `pathname`, `securerandom` and `thread` expose limited Blood implementations; the evaluator is single-threaded.

The Rails 8.1 fixture reaches I18n but **does not initialize Rails**. For a smaller working example, put `require "bundler/setup"`, `require "rails/version"` and `puts Rails.version` on separate lines in `version.rb` and run it with `--runtime blood` and `BUNDLE_GEMFILE` set to the app's absolute Gemfile path.

### Try a Rack request without starting Rails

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

### Offline native regions

```sh
./hgb run app.rb --runtime blood --profile-out profile.json
./hgb run app.rb --runtime blood --profile-in profile.json -o app
./app --trace
```

Training executes the program and records body source, receiver identities, argument shapes, calls and loop back-edges. Treat the profile as private source code. Build in `nix develop` or set `HGB_RUNTIME_SRC` to the matching trusted `src` directory. The executable reloads the original absolute entry path. Repeated pure integer methods and those with observed loops can use native workers. Live method version, body, receiver and argument guards run before choosing the worker. Changed code and other shapes stay interpreted; arithmetic failures do not replay the call.

### JRuby (without CRuby)

Use `--runtime jruby` with a JRuby 10.1 distribution, JDK 21, `blood` and a C compiler. Set `JAVA_HOME` and put `jruby` on `PATH` or set `HGB_JRUBY` to its executable. Use a trusted JRuby-compatible bundle: for SQLite on Rails 8.1 the integration test uses `activerecord-jdbcsqlite3-adapter` 81.0.pre1, not the CRuby `sqlite3` extension.

```sh
./hgb rails path/to/app --runtime jruby --native app/services/pricing.rb -o ./ledger
./ledger
./ledger runner 'p [RUBY_ENGINE, Pricing.method(:total).owner]'
./ledger server -b 127.0.0.1
```

The builder runs JRuby, not CRuby. The executable loads `libjvm` in-process and registers the compiled Blood methods via JNI. It still needs the JDK, JRuby distribution and application bundle at their build locations. There is no fallback to CRuby. This is not an all-Blood implementation of Rails.

### With CRuby (default)

Use a trusted application with its bundle installed. Put `blood`, a C compiler and the app's Ruby (3.4+ with development headers and shared `libruby`) on `PATH`. Set `HGB_APP_RUBY` to the absolute Ruby executable if the compiler shell has a different version. Use the same gem environment when running the saved host.

```sh
RAILS_ENV=test ./hgb rails path/to/app
./hgb rails path/to/app -- runner 'puts Rails.version'
./hgb rails path/to/app --native app/services/pricing.rb -o ./ledger
./ledger server -b 127.0.0.1
```

With no Rails command the host initializes `config/environment.rb` and exits. Arguments after `--` or passed to a saved host go to the app's `bin/rails`. The executable records the absolute app path; it does not bundle the app, gems, database or Ruby library.

### Compiling a service on either runtime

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

`jruby test/rails_boot.rb ./hgb` and `ruby test/rails_boot.rb ./hgb` generate isolated apps, lock installed gems locally and compare database-backed responses with the same engine's ordinary `bin/rails`. Install Rails 8.1.4.1 and Puma, plus `tzinfo-data` and the JDBC adapter on JRuby, or `sqlite3`, `image_processing` 1.x and `debug` on CRuby.

For a pure scalar native service, `HgbNative::Batch.total([[125, 3, false], [150, 2, true]])` calls the compiled method over rows and returns `[375, 0]`. This is opt-in; the scalar method remains available. `RAILS_ENV=test ./ledger-host runner "$PWD/bench/rails_batch.rb"` compares Ruby, scalar native and batch calls, including conversion and SQLite request timings.

## Sinatra and Hanami

Run the web framework on Ruby. `hgb run` does not host a Rack app or link dynamic gems, and `hgb rails` requires a Rails project. For a native service in a Sinatra route or Hanami action, compile a **top-level** function, not the Rails class above:

```ruby
# pricing.rb
#: (Integer, Integer) -> Integer
def total(price, quantity)
  price * quantity
end
```

```sh
./hgb pricing.rb --target cdylib -o pricing.dylib
```

Load the library once during app boot (on Linux, use `.so`). This example uses the `fiddle` gem and assumes inputs already fit signed 64-bit integers:

```ruby
require 'fiddle'
library = Fiddle.dlopen(File.expand_path('pricing.dylib', __dir__))
i64 = Fiddle::TYPE_INT64_T
price = Fiddle::Function.new(library['hgb_total'], [i64, i64], i64, need_gvl: true)
trap_code = Fiddle::Function.new(library['blood_last_trap_code'], [], Fiddle::TYPE_INT32_T, need_gvl: true)
Object.define_method(:total) do |amount, quantity|
  result = price.call(amount, quantity)
  status = trap_code.call
  raise RangeError, "Blood trap #{status}" unless status.zero?
  result
end
```

Call `total(125, 3)` in the route or action. Rack integration requests on CRuby 4.0.10 returned `375`, `300` and a 404 for a missing route on both Sinatra 4.2.2 and Hanami 3.1.0, with and without the native function. Routing, parameter conversion and response handling stayed in Ruby. Blood-only interpretation stopped at `Rack.autoload` for Sinatra and `Zeitwerk`'s `real_mod_name.rb` for Hanami, before either could serve a request.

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

Exit `0` means all selected rules were proved, `1` means at least one was violated, and `2` means inconclusive or invalid input. Unsupported operations in selected actions and unreachable terminal labels do not pass. `--json` includes the action sequence and source lines for replay. See [the verification plan](PLAN.md) for an isolated Active Record replay and model limits.

For guards that read extra attributes, use `--inputs` with fixed strings or `null`. For example, check whether a legacy Chatwoot import can be abandoned just before the fifteen-minute threshold:

```sh
./hgb verify build/chatwoot --actions 'abandon!' --initial processing \
  --forbid DataImport.status=abandoned --serialized --age 899 \
  --inputs '{"data_type":"contacts","source_provider":null}'
```

`--age` is the initial age of `updated_at` in seconds. Time stays frozen; a persisted enum change resets the age to zero. At 900 seconds the same rule is violated, as intended by Chatwoot. Each invocation checks one input partition, not all possible values. Inputs are printed in the report; do not supply secrets.

`--serialized` explicitly assumes a clean record, successful persistence and no interference. It permits a method consisting of a single `with_lock` block with an optional trailing `reload`. Simple single-expression predicate helpers, literal string membership, equality, `blank?` and comparisons with duration constants are supported. This does not prove correctness under concurrent access or failed writes.

## Check types in Ruby

```ruby
#: (Array[Integer], Integer) -> Array[Integer]
def append(values, n)
  values << n
  values
end

numbers = [1, 2] #: Array[Integer]
puts append(numbers, 3)
```

`hgb --check examples/typed.rb` parses, folds and checks the program without emitting code, running it or invoking Blood. Use `--inspect` to see the resulting signatures.

Optional `#:` comments use a subset of inline RBS notation. Put a signature before a top-level or instance `def` (omit `self` from the parameter list), or a type after a local assignment. The types are `Integer`, `Float`, `String`, `bool`, `Array[Integer]` and `Array[Float]`. A signature constrains every call and the method body, even if there are no callers. An assignment annotation checks that value, not future rebindings of the name. Annotations never coerce values or add runtime checks. CRuby treats them as comments.

## Compare native code with CRuby

```sh
nix develop
blood build hgb.main -o hgb
./hgb --diff
./hgb --diff examples/typed.rb
```

With no file, `--diff` requires the folding model below to prove its invariant, then batches all 628 expressions into one Ruby array and compares its printed values in model order. With a file, it compiles a snapshot to a temporary executable and runs that executable and the same source under `ruby --disable-gems --enable-frozen-string-literal -EUTF-8`. Both must exit successfully with byte-identical stdout and stderr. The first difference reports the stream, line and byte. Each run has a ten-second limit; output is captured in memory. **Only compare trusted programs**: both versions execute on your machine.

This follows [Spinel's CRuby comparison policy](https://github.com/matz/spinel/blob/master/CONTRIBUTING.md). The development shell and flake check use CRuby 4.0. Outside that shell, put CRuby on `PATH` for `--diff`. Neither normal compilation nor the native executable requires Ruby. Differential checks cover the tested programs, not every Ruby program or every runtime error.

## Inspect the compiler

```sh
nix run .#viewer -- examples/arrays.rb
mkdir -p build
nix run .#viewer -- examples/fib.rb --stage types --png build/fib.png
nix run . -- --inspect examples/fib.rb
```

The native viewer (Apple Silicon macOS) opens on **Graph**. Click a Ruby expression line or a connected node to follow its operands, inferred types and folded values. Follow a read to its binding or a call to its method result. **Back** retraces your selections. Try the Math sample to see how parentheses change the graph.

For example, save this as `flow.rb` and compare `./hgb --inspect flow.rb --optimizations` with `nix run .#viewer -- flow.rb`:

```ruby
def price(n)
  if n > 2
    n * (6 + 1)
  else
    n + 1
  end
end

items = [3, 4]
puts price(items[0])
```

Select line 10 to see the call. Its argument `#18` reads `items[0]` through the binding `#15`. The inferred `Integer?` allows a missing entry, so the generated `rb_price` checks the argument before comparing it. Follow the call to result `#12`, then the multiplication `#8` to see `#7` fold from `6 + 1` to `7`. **Graph** shows static dependencies, not the executed branch. The native program prints `21`.

Press **5** for the **Model lab**. Change any number or operator and step through both reductions. One uses Ruby precedence; the other forces the left pair to fold first. This experiment uses the compiler on the displayed expressions, independently of the open file.

Keys **1–6** select `--stage tokens`, `tree`, `types`, `blood`, `model` or `graph`. `--png` renders the selected view offscreen into an existing directory. The terminal command works without a display. Both inspect source without running it. A failed stage leaves earlier stages visible.

The compiler model uses Blood's `verify` library to exhaustively compare parsing and folding against an independent sum-of-products evaluator. It covers all 628 expressions with one to three literals from `-1, 0, 1, 2` joined by `+`, `-` or `*` without parentheses. The verdict applies to this finite grammar, not to the open file or the entire compiler.

## Ruby subset

- `puts` with zero or one argument, multi-argument `p`, `putc` and single-value `print` (including `print integer.chr`). Parallel assignment supports matching lists of locals and expressions. Endless methods, ternaries and early returns in loops are supported; iterator blocks cannot return from their enclosing method.
- Binary64 arithmetic, mixed numeric comparisons, floating-point powers, `to_i`, `to_f`, `Math::PI`, `Math.sqrt`, `Math.sin` and `Math.cos`. Dense `Array[Float]` supports indexing, updates, generation and appending. Missing reads and writes leaving holes trap instead of representing `nil`. A two-element `[Integer, Float]` result can be printed, not used as a general heterogeneous array.
- Decimal signed 64-bit integers, `+`, `-`, `*`, `**` with nonnegative integer exponent, floor division `/`, `%`, `~`, `&`, `|`, `^`, parentheses, and integer comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`). Native executables use Blood big integers for supported growing loop recurrences and oversized powers and shifts of integer literals. This is not general overflow promotion. Integer literals, dynamic machine shifts, array elements, arguments and conversions to signed 64-bit integers remain checked. Wide left shifts and estimated power sizes are limited to 67,108,864 bits. Division by zero traps.
- Integers and Floats support `integer?`, `zero?`, `positive?`, `negative?`, `abs`, `magnitude`, `to_int`, `floor`, `ceil` and `truncate`. Integer receivers allow a precision on the last three and also support `ord`, `pred`, `next`, `bit_length`, single-bit indexing, `allbits?`, `anybits?`, `nobits?`, `gcd`, `lcm`, `div`, `remainder` and `digits` with an optional radix. `div` rounds down; `remainder` takes the dividend's sign. `digits` requires a nonnegative machine integer and radix ≥ 2.
- Integer arrays support `at`, `first`, `last`, `take`, `drop`, `reverse`, `compact`, `equal?` (identity), `index`, `include?`, `uniq`, `min`, `max`, `minmax`, `sort`, `sort!`, `rotate` and `rotate!`. `first` and `last` without a count return an element or `nil`; with a count they return an independent array. Comparing `nil` with another element traps. Sorting and extrema do not accept comparator blocks.
- Immutable UTF-8 strings support `ord`, `chr`, `codepoints`, `chop`, `chomp` (including a text separator or literal `nil`), `reverse`, `to_s`, `delete_prefix` and `delete_suffix`. `ord` traps on empty text. Double-quoted strings accept `\u{41 9879}` and other lists of Unicode scalar values. Both text and mutable buffers support `empty?`, `ascii_only?`, string arguments to `start_with?` / `end_with?` (including zero or multiple alternatives) and Ruby 4 character selectors for `strip`, `lstrip` and `rstrip`. For example, `s.strip("a-z", "^x")` trims lowercase ASCII except `x`.
- Boolean literals `true` and `false`, nullable integers, `nil`, `.nil?` and chained local assignment. Conditions treat only `nil` and `false` as false. Nested `while` and `until` loops; initialize loop-carried locals before the loop. Locals and indexed elements support arithmetic and bitwise compound assignments.
- Integer arrays with holes: `[]`, `[1, nil]`, `Array.new(count, value)`, `Array.new(count)`, `(first..last).to_a`, `(first...last).to_a`, `a[i]`, `a[i] = value`, `a << value`, `a.push(value)`, `.dup`, `.length`, `.size`, `.empty?`, `.shift`, `.pop`, `.reverse!` and equality. Negative indices count from the end. Missing reads and empty removals return `nil`; a distant write extends the array, leaving `nil` in the gap. Writing before the start or using a missing value in arithmetic traps. `--inspect` reports indexed reads as `Integer?`; an unguarded read cannot satisfy a declared `Integer` result.
- Fixed-layout classes and positional `Struct.new(:x, :y)` with all arguments supplied. Define `initialize` with unconditional `@field = expression` assignments before methods that use those fields. Instance methods support `self`, implicit receivers, field updates, `attr_reader`, `attr_writer` and `attr_accessor` on initialized fields. An initializer can invoke instance methods after setting up the fields. Implicit calls prefer instance methods over top-level helpers. Call methods with parentheses when passing arguments. No inheritance, reopening or dynamically added fields. Use executable or WASI targets for classes, not scalar library exports.
- A value tested with `is_a?` can flow through fields, calls and locals as a tagged union of `String`, `Integer` and `Array[Integer]`. Narrow it with a guard before using type-specific operations. This does not turn every local into a dynamic Ruby value.
- For user-defined classes, `case node; when Leaf then ...` and `node.is_a?(Leaf)` also support recursive visitors over heterogeneous trees, including array elements, string-keyed environments and mutually recursive methods. These programs use native methods with tagged values, not a Ruby VM. The compiler checks method names and arities against the closed set of classes, not that every possible receiver supports a call. A wrong runtime tag traps. This path does not support type annotations, keyword dispatch or arbitrary Ruby features.
- A field or local may hold `nil` or an instance of one inferred class, including recursive structures. Nullable integer arrays can use a shared class-local array constant as a fallback. Calling an instance method on `nil` traps, including methods that never read `self`.
- Homogeneous arrays of strings, mutable buffers or objects support indexing, length and append. Missing object reads yield `nil`; missing string reads trap. String arrays support indexed replacement. String `+`, decimal `.to_i`, integer `.to_s`, `.strip` and `.split(delimiter)` work with immutable strings. `s[i]` and `s[start, length]` select characters (bytes on binary buffers). Missing slices or results that cannot be represented as UTF-8 text trap. `.bytes` returns an independent integer array.
- String-keyed hash literals preserve insertion order and can mix integer and string values. They support `[]`, `[]=`, `delete`, `key?`, `has_key?`, `keys` and length. Deletion returns the removed value or `nil`. A missing `[]` returns `nil` except in string-only hashes, where it traps. Integer-valued hashes support two-parameter `each`; replacing values during iteration is allowed, insertion or deletion traps.
- Native `Thread.new(i) { |n| ... }` can be the body of a range `map` or `Array.new` block. Pass the index explicitly. Workers run in isolation, can yield with `Thread.pass`, and return a scalar, immutable string or fresh integer-array literal. Read `.value` in input order. No captured locals, shared writes, worker I/O or general Ruby thread API. `String#byteslice` and `sum` operate on bytes.
- Native executables support top-level `File.open(path, "r")` with `each_line`, `File.open(path, "w")` with `puts(text)`, and `File.delete(path)`. Use literal modes and block-scoped handles. Input is a UTF-8 snapshot, not a live stream. These operations access the real filesystem and are not available on WASI or library targets.
- Quoted UTF-8 strings, common escapes and double-quoted expression interpolation such as `"id=#{i + 1}"`. `%w[...]` builds a string array. `index` returns a character position or `nil`, with an optional starting offset. Use `include?` for containment and `gsub` with literal string arguments for replacement. Use `+"..."`, `.dup`, `.b` or repetition to get mutable strings. `<<` and `setbyte` mutate the shared buffer. `bytesize`, `getbyte`, `length` and `start_with?` distinguish bytes from characters. `require 'json'` supports `JSON.parse(text).size` and `.length` via Blood's JSON parser, not arbitrary JSON object access.
- Read-only `ARGV.length`, `ARGV.size` and `ARGV[i]` (strings). Negative indices count from the end; missing arguments trap instead of yielding `nil`.
- Top-level `def` with or without parentheses around parameters. Calls may span lines and stand alone for their side effects. Method bodies can refer to later method and class definitions. Define methods before executing calls to them.
- `sort_by` on integer arrays computes one integer key per yielded element and preserves the order of ties. Nested integer arrays support aliased rows, reads, writes and `map` on integer rows. `inspect` on integer arrays returns text.
- Literal `printf` formats support `%s`, `%i`, `%d`, and `%%`. Native programs can use `$stderr.puts`, `Process.clock_gettime(Process::CLOCK_MONOTONIC)` and `Float#round` with constant precision.
- Hexadecimal integers, module-scoped constants, runtime constant initialization, explicit writers (`def value=(n)`), parallel field assignment, low-precedence `and` and `or`, and methods ending in `!`.
- Decimal separators, integer constants, `<<` and `>>` shifts, statement separators, `then`, `elsif`, statement `if`/`unless` and top-level `raise` guards. `!` tests truthiness; `&&` and `||` short-circuit and return an operand when both operands have compatible types.
- `Integer#times`, `(first..last).each`, `(first...last).each`, `array.each` and `array.each_with_index` accept braces or `do`/`end`, block-local names, and updates to existing locals. `break` and `next` without values target the innermost loop. Range `map`, `Array.new`, and integer- or object-array `sum` and `count` value blocks support `_1`, new local bindings and conditional results. A method consisting of a single `yield` can take a literal block; block `return` requires a tail call.
- Symbol-keyed records such as `{title: "Pen", price: 3}` have fixed fields. Read them with literal keys such as `item[:price]`. They are not mutable general-purpose hashes.
- String constants and integer globals initialized unconditionally at top level are supported. Direct assignments in a `while` or `until` can introduce locals used after the loop; zero iterations leave them `nil`.
- Required keyword arguments after positional parameters, `def self.name` on a class or module, and top-level `define_method(:name) { |arg| expression }` without captures. Module instance variables can be initialized before the singleton methods. Scalar library and native Rails signatures remain positional.
- `ARGV[i].to_i` and `(ARGV[i] || integer_expression).to_i` support signed decimal prefixes and lazy defaults on missing arguments. `Integer(ARGV[i] || integer_expression)` instead validates the whole argument, including base prefixes.
- Methods can assign locals before their result expression. Results can use `if` or `unless` with a boolean condition and an `else` branch, an implicit return, explicit `return`, or a `return value if condition` guard.

Outside the tagged visitor path, each parameter, field and result has one inferred type. Method calls are resolved at compile time. Mutable string, array and object assignments preserve identity across calls. Except for proven local or reusable allocations, pools live until program exit; there is no general garbage collector. These features apply to AOT executables, not the separate Blood interpreter or Rails service ABI.

## Bloodshot short

On Apple Silicon with Xcode command line tools and Ruby, run `nix shell nixpkgs#ffmpeg-headless -c bash video/render.sh`. It uses the pinned Bloodshot 0.1.1 Metal renderer to create `build/film/hgb.mp4`, `poster.png` and the editable `hgb.json`. Edit `video/hgb.rb` to change the cut.

## RubySpec differential checks

Run the fixed selection of 68 upstream files with CRuby 4, Prism and trusted checkouts of `ruby/spec` and `ruby/mspec`. No gems or Ruby runtime are linked into the generated programs.

```sh
git clone https://github.com/ruby/spec build/ruby-spec
git -C build/ruby-spec checkout 1e9bdcb94f8442c00d78c21b4670866d118962e8
git clone https://github.com/ruby/mspec build/mspec
git -C build/mspec checkout 521207f313abfaffd56dca274475c56012f90221
ruby --disable-gems -I build/mspec/lib bench/rubyspec.rb ./hgb build/ruby-spec build/rubyspec.json
```

Use a new report path. To select other files, append paths relative to `build/ruby-spec`. MSpec runs the original examples on CRuby. The adapter translates whole, unambiguous examples with supported assertions into probes, substitutes MSpec integer fixtures, and compares native output against CRuby with `--diff`. This tests the values under assertion, not a native implementation of MSpec. The report separates matches, unsupported examples (including hooks and complex matchers), compiler rejections and failures. Failed probes or zero matches fail the command. See [measured coverage](OPTIMIZATION_PLAN.md) for the denominator and limitations.

## Loop, array and output benchmarks

For **native output coverage**, run `ruby --disable-gems bench/spinel.rb ./hgb /path/to/spinel build/coverage --coverage`. This runs trusted code without a timeout. Use an isolated environment: the pinned `bm_io_wordcount` creates and deletes `/tmp/spinel_io_wf.txt`. The harness checks every `benchmark/bm_*.rb` and compares accepted programs with CRuby 4, including exit success and both raw output streams. `summary.json` distinguishes rejected files, execution failures, byte-exact matches and timing-only comparisons. The gate requires every file to pass. Only `bm_sort_by.rb` may vary on stderr: CRuby must produce different elapsed times on two runs with identical stdout, and every timing line must have the matching checksum size in order and a finite nonnegative duration in milliseconds. The report preserves those stderr streams. `hgb --diff` still requires byte equality. This measures a benchmark corpus, not a percentage of the Ruby specification.

Compare trusted, unmodified Spinel benchmarks on CRuby 4 with `ruby --disable-gems bench/spinel.rb ./hgb /path/to/spinel build/results bm_fib bm_nqueens bm_sieve arrays`. The output directory must not exist. With `blood` and `hyperfine` on PATH, this checks both native executables against CRuby before measuring process wall time (3 warmups, 15 samples, compilation excluded). See `summary.json` and each case's `hyperfine.json`; failed comparisons are not timed.

`bench/puts.rb` prints 50,000 integers. For `puts Array.new(count, value)`, hgb formats one line and repeats it in batches of at most 8 KiB, without allocating the array. Immediate `.length`, `.size` and indexed reads of a filled array also avoid the allocation. Arrays stored in variables or passed to methods retain normal aliasing. Compare output with `hgb --diff bench/puts.rb` before timing with stdout redirected away from the terminal.

`bench/loop.rb` runs four million dependent integer updates. `bench/arrays.rb` grows a 500,000-element array and updates and sums it six times. Compile each file once, then time the executables separately from compilation. For example, with Spinel, Ruby and Hyperfine on `PATH`:

```sh
nix build
mkdir -p build
for name in loop arrays puts; do
  file=bench/$name.rb
  ./result/bin/hgb "$file" -o build/hgb-$name
  spinel "$file" -o build/spinel-$name
  hyperfine -N --warmup 2 --runs 10 "build/hgb-$name" "build/spinel-$name" "ruby $file" "ruby --yjit $file"
done
```

## Develop

The Nix flake pins Blood 0.0.25, its standard library and the matching package sources for Apple Silicon macOS and x86-64 or arm64 Linux. Run `nix develop` from the repository root. It populates the ignored `pkg/` directory for `workspace.blood`; no global install or separate package fetch is needed. The compiler uses `verify`; only the viewer depends on `ui` and `ui.app`.

```sh
nix develop
blood test
blood check
blood lint
blood build hgb.main -o hgb
./hgb examples/fib.rb -o fib
./fib
```

`nix build` packages the compiler with its Blood toolchain. `nix flake check` runs the Blood tests and checks native output. See the [Blood skill](https://github.com/anomalyco/blood/blob/v0.0.25/skills/blood/SKILL.md) or `blood guide` for language help.
