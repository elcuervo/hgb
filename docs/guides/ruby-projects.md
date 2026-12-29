# Run a Ruby project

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
