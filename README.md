[![hgb — Write Ruby. Drip Blood.](site/readme.png)](https://hgb.dev/)

**Ahead-of-time compiler · Built in [Blood](https://blood-lang.org/)**

hgb checks a [subset of Ruby](docs/ruby-subset.md) for unreachable branches and type errors before compiling it to a standalone executable. [Try the proof checker](https://hgb.dev/#proof) without running your code.

[Install hgb ↓](#02--install) · [First build](#03--first-build) · [Compiler tour](https://hgb.dev/#viewer) · [Benchmarks](#04--native-benchmarks) · [Docs](docs/README.md)

## 02 / Install

The native gem bundles `hgb`, `hirb` and the matching Blood toolchain. For a published release:

```sh
gem install hgb
hgb --version
```

Or build the development version with [Nix](https://nixos.org/download/):

```sh
curl -fsSL https://hgb.dev/install.sh | sh -s -- --source
export PATH="$HOME/.hgb/bin:$PATH"
```

Add the `export` line to your shell profile. Prefer a precompiled package? The [installer](site/install.sh) also supports [published releases and offline archives](docs/development.md#precompiled-packages) without Nix.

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

### Inside the compiler

[![The Passes view highlights the Ruby comparison and shows the exact Blood emitted for it.](site/viewer/passes.png)](https://hgb.dev/#viewer)

`hgb --inspect fib.rb --optimizations` explains the rewrites. `hgb --proof fib.rb` reports branch exclusions and type errors without running the file. [Open the native viewer ↗](docs/guides/compiler-inspection.md)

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

In the [75-program comparison](https://hgb.dev/#benchmarks), hgb ran **2.25× as fast as Spinel** by geometric mean. Both matched CRuby’s stdout on all 75 programs. hgb was faster on 60, produced smaller binaries on all 75 and used less peak memory on 69.

Apple M5 Pro · macOS arm64 · 15 launches per program · startup included, compilation excluded. [Methodology and newer compiler measurements ↗](docs/performance.md)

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
