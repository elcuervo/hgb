<img src="site/hgb.svg" alt="hgb" width="176">

**An ahead-of-time Ruby compiler written in [Blood](https://blood-lang.org/).**

[Website](https://elcuervo.github.io/hgb/) · [Install](#install) · [Releases](https://github.com/elcuervo/hgb/releases) · [Examples](examples/) · [Documentation](docs/README.md)

hgb (short for **hemoglobin**) compiles a [subset of Ruby](docs/ruby-subset.md) into standalone native executables. It infers types, generates Blood source and calls `blood build`. **You don't need Ruby to compile or run the result.**

On [75 Spinel benchmarks](docs/performance.md), both compilers matched CRuby's stdout. hgb ran **2.13× as fast** by geometric mean, with faster runs on 55 programs, smaller binaries on all 75 and lower peak memory on 69. [Explore the compiler](https://elcuervo.github.io/hgb/#viewer) or [compare individual programs](https://elcuervo.github.io/hgb/#benchmarks).

## Install

The [precompiled packages](https://github.com/elcuervo/hgb/releases) include hgb and its matching Blood toolchain. **No Nix, Ruby or source checkout required.** For native builds, use Xcode Command Line Tools on Apple Silicon macOS 15+ or Clang 16+ with LTO support on Linux (glibc, x86-64 or arm64).

```sh
curl -fsSL https://github.com/elcuervo/hgb/releases/latest/download/install.sh | sh
export PATH="$HOME/.hgb/bin:$PATH"
```

The [installer](site/install.sh) verifies the archive's SHA-256 before extracting it. Add the `export` line to your shell profile to keep `hgb` and `hirb` on your path. See [manual installation](docs/development.md#precompiled-packages) for offline setup.

## Quick start

```sh
echo 'puts "Hello from hgb!"' > hello.rb
hgb hello.rb -o hello
./hello
```

The executable prints `Hello from hgb!`. Run `hgb hello.rb` without `-o` to read the generated Blood, or try the [Fibonacci example](examples/fib.rb).

<details>
<summary>Build hgb from source</summary>

For development, [Nix](https://nixos.org/download/) with flakes provides the pinned Blood toolchain and SDK.

```sh
git clone https://github.com/elcuervo/hgb
cd hgb
nix develop
blood build hgb.main -o hgb
./hgb --inspect examples/fib.rb
```

</details>

## Try Ruby interactively

Run `hirb` from the precompiled package, `nix run .#hirb` from a checkout, or `./hgb hirb` after building locally.

```console
hirb> n = 21
=> 21
hirb> n * 2
=> 42
```

`hirb` keeps variables and methods between inputs. `_` holds the last result. Use `:reset` to start over, `:help` for commands or `exit` to quit.

Only enter trusted code. `hirb` uses hgb's Blood interpreter, not CRuby or the ahead-of-time compiler. To test whether code compiles, save it to a file and run `hgb --check FILE.rb`.

## What you can do

- **[Inspect a program](docs/guides/compiler-inspection.md).** Use `hgb --proof FILE.rb` for branch exclusions and type errors, or follow an expression into generated Blood with `--inspect --optimizations` and the native viewer.
- **[Compare with CRuby](docs/guides/differential-testing.md).** `--diff` runs both versions and compares stdout and stderr byte for byte. Only use it with trusted code.
- **[Build for other targets](docs/guides/targets.md).** Run programs under WASI or export methods to WebAssembly and shared libraries with JavaScript or C bindings.
- **[Run a project](docs/guides/ruby-projects.md).** Link multiple Ruby files with `hgb run`.

## Where it differs from Ruby

hgb is in active development. It infers one concrete signature per method. Classes have fixed fields; inheritance and reopening classes aren't supported. See the [Ruby subset](docs/ruby-subset.md) for exact limits.

[Rails support](docs/guides/rails.md) is separate from native compilation. Hybrid hosts use CRuby or JRuby. The Blood-only interpreter is experimental and incomplete.

## Contributing

Start with the [compiler map](src/README.md), [development setup](docs/development.md) and [testing guide](docs/testing.md). See [performance](docs/performance.md) for benchmark results and methodology.

[MIT license](LICENSE) · [Security and trust model](SECURITY.md)
