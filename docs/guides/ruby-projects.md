# Run a Ruby project

```sh
nix develop
blood build hgb.main -o hgb
./hgb run path/to/project --check
./hgb run path/to/project --proof
./hgb run path/to/project --proof --excluded
./hgb run path/to/project --proof --summary
./hgb run path/to/project -- inbox archive
./hgb run path/to/project --diff -- inbox archive
./hgb run path/to/project -o build/my-program
./build/my-program inbox archive
```

Pass a directory with `main.rb` or an explicit entry file. The project linker uses Ruby and Prism at compile time, never `require` or `eval` on the application. It follows literal `require_relative` directives, links reachable top-level methods, `include`d module helpers and `def self.method` calls, then compiles the linked program with Blood. The resulting executable needs neither Ruby nor the project files. `--check` stops before code generation. `--diff` **executes the original project under CRuby** and compares both streams and successful exits with the native build. Use only trusted, unchanged files.

Keep directives and definitions before executable statements. Dependencies may declare methods, simple modules and classes without inheritance, but may not run top-level code. Use multiline method definitions with positional parameters. Uncalled bodies aren't compiled. Dynamic loading, gems, Rails autoloading, Active Record and booting a Rails server are not supported. Diagnostics identify the original file and line; columns refer to the linked expression.

## Find impossible branches across files

`hgb run DIR --proof` uses the same static linker as `--check`. It lists the entry and its dependencies, then groups decisions under `main` and the linked Ruby methods. It neither builds a native executable nor runs the application. A loaded file can have no linked methods; this is **not** a scan of every file in the directory.

For example, save these two files together:

```ruby
# price.rb
module Prices
  def total(n)
    if 2 * 3 < 7
      n * 7
    else
      0
    end
  end
end
```

```ruby
# main.rb
require_relative 'price'
include Prices
if ARGV.size > 0
  puts total(3)
end
```

Run `hgb run main.rb --proof` to see both outcomes of the argument check and the decision in `Prices#total` at `price.rb:4`. The caret points to the decision in the original Ruby line, before folding or renaming linked calls. A color terminal highlights the source; pipes, redirected output, `NO_COLOR` and `TERM=dumb` keep the text and caret without color.

Run `hgb run . --proof --excluded` to keep only the impossible outcome: `6 < 7` is truthy, so the falsy result is excluded. The totals still count **all** sites and outcomes.

Use `hgb run . --proof --summary` for counts instead of the branch tree. Here the project has **1 of 4 outcomes excluded** and **1 of 2 sites affected**. `price.rb` accounts for the exclusion; both outcomes in `main.rb` remain possible. Every loaded file gets a row, even if it has no linked decisions. A site is a decision, not a line: two decisions on one line count separately. A test inside an unreachable arm contributes two excluded outcomes but only one affected site.

Choose at most one of `--excluded` and `--summary`, after `--proof`. Proof commands take no application arguments.

Each linked method is analyzed independently, even when its caller has an unknown guard. Possible means allowed by the model, not observed in Ruby. Both arms can be excluded if earlier control flow prevents the test itself. A reason such as `ready is falsy after L7` points to line 7 in the same original file. An incomplete search reports its limit or uncertainty instead of declaring any arm impossible. See [how to read the proof](compiler-inspection.md#is-a-path-impossible-or-just-unobserved).

A type error, even on an excluded arm, leaves the tree or summary on stdout and sends a diagnostic with the original file and line to stderr. Link, parse or fold errors stop the analysis before a report is available. An incomplete search gives no exclusion counts, but type checking still runs. A complete, well-typed report exits `0` whether or not it finds exclusions. Project or type errors exit `1`; invalid arguments and incomplete searches exit `2`.

## Check a project from Ruby or Rake

With the native `hgb` gem installed, use `Hgb.audit` to check each Ruby file independently. Unlike `hgb run --proof`, it does not start from an entry point or follow calls across files. It never runs the target.

```ruby
require 'hgb'

result = Hgb.audit('lib')
$stderr.write(result.stderr)
unless result.stdout.empty?
  result.report.fetch('results').each do |file|
    puts "#{file['file']}: #{file['status']} (#{file['excluded']} exclusions)"
  end
end
exit result.exitstatus
```

The default format is JSON. Use `format: :text` for terminal output or `Hgb.audit('lib', format: :sarif)` for code scanning. `result.stdout` and `result.stderr` are the original streams. `result.report` parses JSON or SARIF on demand, including reports with rejected files. Check `result.success?` or `result.exitstatus`: audit returns `0` for a complete check even with exclusions, `1` for rejected files and `2` for skipped or incomplete checks, including an empty directory.

The gem uses its own bundled executable, not `hgb` on `PATH`. To use a source build, pass `binary: './hgb'` to any check or to the Rake task. This is a path, not a shell command. `Hgb.flow('app')` and `Hgb.workers('.', worker_bases: ['Service::Job'], queues: 'config/queues')` run the [Prism-based checks](rails.md#trace-a-local-value-without-booting-rails) instead of the compiler. They require CRuby with Prism and accept JSON or text.

### Share one check with Rake

Save `.hgb.yml` in the project root:

```yaml
mode: audit
path: lib
format: text
```

Add this to a trusted Rakefile (Rake is optional). Do not add an `:environment` prerequisite.

```ruby
require 'hgb/rake_task'
Hgb::RakeTask.new
```

Run `bundle exec rake hgb`. The task forwards both streams and the check's exit status. Use `Hgb::RakeTask.new(:jobs, config: 'jobs.yml')` to register another check under `rake jobs`. The task doesn't boot Rails, but Rake itself executes the Rakefile. To inspect an unfamiliar checkout, call `Hgb.project(config: 'checkout/.hgb.yml')` from a trusted Ruby script instead.

Only `Hgb.project` and the task read configuration. Without a file, both default to a JSON audit of `.`. An explicit `config:` must exist. Paths are relative to the configuration file's directory, except `queues`, which is relative to the worker project `path`. For example, `jobs.yml` can select extra job classes and an iteration contract:

```yaml
mode: workers
path: .
worker_bases: [Service::Job, Billing::Job]
iteration_module: Iteration
queues: config/queues
```

Use one YAML mapping. `mode` is `audit`, `flow` or `workers`; `path` is a relative path without `..`; `format` is `json`, `text` or (audit only) `sarif`. The three worker-specific options above are optional. Use literal strings, quoting ambiguous values such as `"on"`. Duplicate or unknown keys, flags in place of paths, tags, aliases, ERB and executable overrides are rejected. Invalid configuration raises `Hgb::ConfigError` in Ruby and exits `2` in Rake.

## Link a Rails helper

To run real Rails code without booting the framework, put this entry next to a Chatwoot checkout named `chatwoot`:

```ruby
require_relative 'chatwoot/app/helpers/cache_keys_helper'
include CacheKeysHelper
puts get_prefixed_cache_key(42, ARGV[0])
```

Run `./hgb run main.rb -- inbox` to print `idb-cache-key-account-42-inbox`. `ruby --disable-gems test/projects/project.rb ./hgb build/chatwoot build/fizzy` compares the actual helpers and model namespaces in both pinned checkouts with CRuby.

For RubyBench, `HGB_HARNESS=once ./hgb run path/to/benchmarks/loops-times.rb --diff` predefines `run_benchmark` to yield once on both sides, retaining the program's own result checks. This opt-in supports static loader guards and simple entry-point instance variables. It does not run RubyBench's timing or reporting infrastructure.

## Sinatra and Hanami

Run the web framework on Ruby. `hgb run` does not host a Rack app or link dynamic gems, and `hgb rails` requires a Rails project. For a native service in a Sinatra route or Hanami action, compile a **top-level** function, not the Rails class in [Rails](rails.md):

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
