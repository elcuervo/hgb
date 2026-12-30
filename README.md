[![BloodPkg](https://bloodpkg.org/badge/elcuervo/hgb.svg)](https://bloodpkg.org/pkg/elcuervo/hgb/)

[![hgb — Write Ruby. Drip Blood.](site/readme.png)](https://hgb.dev/)

**Ahead-of-time compiler · Built in [Blood](https://blood-lang.org/)**

hgb checks a [subset of Ruby](docs/ruby-subset.md) for unreachable branches and type errors before compiling it to a standalone executable. [Try the proof checker](https://hgb.dev/#proof) without running your code.

[Install hgb ↓](#02--install) · [First build](#03--first-build) · [Compiler tour](https://hgb.dev/#viewer) · [Benchmarks](#04--native-benchmarks) · [Docs](docs/README.md)

## 02 / Install

**[RubyGems](https://rubygems.org/gems/hgb) · Ruby 3.0+**  
RubyGems selects the native package for your platform. It includes `hgb`, `hirb` and the matching Blood toolchain.

```sh
gem install hgb
hgb --version
```

**Standalone installer · no Ruby required**

```sh
curl -fsSL https://hgb.dev/install.sh | sh
export PATH="$HOME/.hgb/bin:$PATH"
```

Add the `export` line to your shell profile. The [installer](site/install.sh) also supports [pinned versions and offline archives](docs/development.md#precompiled-packages).

**Apple Silicon** · macOS 15+ with Xcode Command Line Tools  
**Linux** · glibc on x86-64 or arm64 with Clang 16+ and LTO support

## 03 / First build

### One source. *Two architectures.*

Save this as [`fib.rb`](site/viewer/fib.rb). The same commands work on ARM64 and x86-64.

```ruby
def fib(n)
  return n if n < 2

  fib(n - 1) + fib(n - 2)
end

puts fib(20)
```

```console
$ hgb fib.rb -o fib
$ ./fib
6765
```

hgb infers the types and generates Blood. `blood build` produces the executable. Omit `-o` to read the generated code.

### Which branches are impossible?

```sh
hgb run . --proof --summary
hgb run . --proof --excluded
```

The first command counts excluded outcomes and affected decisions across the project and by file. The second shows the original Ruby line and why the branch is impossible. Both follow literal `require_relative` links from `main.rb` without executing your app. You can also pass an entry file instead of `.`.

A possible outcome is one the model allows, not one a test ran. Even an excluded branch must type-check. [Try the two-file example](https://hgb.dev/#project) · [Project guide](docs/guides/ruby-projects.md)

### Check an existing repository

```sh
hgb audit app
hgb audit app --json
hgb audit app --sarif > hgb.sarif
```

This checks each `.rb` file independently without running Ruby or loading the application. It counts files that pass the AOT front end, files it rejects and checks it skipped, with source locations for impossible outcomes. A rejection can mean unsupported Ruby or missing project context, not necessarily an application bug. Use `hgb run . --proof` instead for linked `require_relative` dependencies.

The version 1 JSON report includes one `results` entry per checked, rejected or skipped path. CLI columns count UTF-8 bytes from 1; `unicode_column` counts Unicode code points. Symlinked files, unreadable or invalid UTF-8 inputs, files over 8 MiB and bounded searches are reported as skipped. Directory traversal does not follow links. Exit codes: `0` complete, `1` rejected files, `2` incomplete or empty scan, invalid usage or I/O failure.

The platform gem also exposes the same report to Ruby and Rake:

```ruby
require "hgb/rake_task"
Hgb::RakeTask.new
```

Add this to your `Rakefile`, set `path: app` in `.hgb.yml`, then run `bundle exec rake hgb`. For a script, `require "hgb"` and call `Hgb.audit("app").report`. [Ruby API, configuration and exit codes](docs/guides/ruby-projects.md)

### Find a failing input

```sh
hgb verify app --bugs --runtime blood
hgb verify app --bugs --html > review.html
hgb verify app --bugs --against ../previous/app --json
```

Use `--runtime blood` to check Ruby methods without Ruby or Prism. It handles a smaller subset than the default Prism scan. Neither scan boots the application. Open `review.html` to follow a finding from the guard to its consequence. [Compare revisions or replay a witness on trusted code](docs/guides/rails.md#find-bugs-and-compare-revisions).

### Inside the compiler

[Explore the eight compiler stages and step through the Fibonacci lookup.](https://hgb.dev/#viewer)

`hgb --inspect fib.rb --optimizations` explains the rewrites. `hgb --proof fib.rb` reports branch exclusions and type errors without running the file. [Open the native viewer ↗](docs/guides/compiler-inspection.md)

[Review a change without running Ruby](https://hgb.dev/#visibility). Follow shared objects with `hgb --inspect after.rb --ownership`, trace writes with `hgb --inspect after.rb --effects`, or compare compiler facts with `hgb --semantic-diff before.rb after.rb`. The native GUI opens the same comparison with `hgb-viewer after.rb --before before.rb`.

<details>
<summary>Try Ruby interactively</summary>

Run `hirb` from the package, `nix run .#hirb` from a checkout, or `./hgb hirb` after building locally.

```console
hirb> n = 21
=> 21
hirb> n * 2
=> 42
```

Variables and methods persist. `_` holds the last result. Use `:reset`, `:help` or `exit`. Only enter trusted code. `hirb` uses the Blood interpreter, not CRuby or the native compiler.

</details>

<details>
<summary>Build hgb from source</summary>

Use [Nix](https://nixos.org/download/) with flakes for the pinned toolchain and SDK.

```sh
git clone https://github.com/elcuervo/hgb
cd hgb
nix develop
blood build hgb.main -o hgb
./hgb --inspect examples/fib.rb
```

</details>

## 04 / Native benchmarks

On [75 unmodified Ruby programs](https://hgb.dev/#benchmarks), hgb ran **2.55× as fast as Spinel** and **40.64× as fast as CRuby** by geometric mean. Both compilers matched CRuby’s stdout on every program.

| Compared with | Faster launches for hgb | Lower peak memory for hgb |
| --- | ---: | ---: |
| Spinel 2026.12.22.1 | 72/75 | 75/75 |
| CRuby 4.0.10, no JIT | 75/75 | 74/75 |

Spinel led on `bm_ackermann`, `bm_splay` and `bm_tarai`. Four timing pairs were within 5%. hgb produced smaller binaries than Spinel on all 75.

Apple M5 Pro · macOS arm64 · median of 15 launches per engine in rotating order · startup included, compilation excluded. [Per-program CSV](site/native.csv) · [Methodology and throughput ↗](docs/performance.md#full-native-comparison-2026-12-29)

[Shipping over HTTP](docs/performance.md#shipping-over-loopback-http) measures five Rack routes over loopback with a fresh Blood interpreter or CRuby process per request. It reports median latency, p95 and requests per second separately from native AOT performance.

## 05 / Compatibility

### Which *Ruby?*

Start with `hgb --check fib.rb`. The compiler infers one concrete signature per method. Classes have fixed fields. Inheritance and reopening classes aren’t supported. [Full Ruby subset ↗](docs/ruby-subset.md)

[Try hirb](https://hgb.dev/#hirb) to run Ruby in the interpreter. Use `hgb run . --proof` to check the methods linked from `main.rb` without running the project. Add `--excluded` to focus on impossible paths. Project linking needs Ruby and Prism.

- [Compare with CRuby](docs/guides/differential-testing.md) · `--diff` executes both versions and compares stdout and stderr byte for byte. Use trusted inputs only.
- [Run a project](docs/guides/ruby-projects.md) · Link multiple Ruby files with `hgb run`. [Rails hosts](docs/guides/rails.md) use CRuby or JRuby; the separate Blood-only interpreter is experimental.
- [Build for other targets](docs/guides/targets.md) · Run under WASI or export methods to WebAssembly and shared libraries with JavaScript or C bindings.

---

[Examples](examples/) · [Compiler map](src/README.md) · [Development](docs/development.md) · [Testing](docs/testing.md) · [Security](SECURITY.md) · [MIT license](LICENSE)
