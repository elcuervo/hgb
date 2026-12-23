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

## Inspect the compiler

```sh
nix run .#viewer -- examples/arrays.rb
mkdir -p build
nix run .#viewer -- examples/fib.rb --stage types --png build/fib.png
nix run . -- --inspect examples/fib.rb
```

The native viewer (Apple Silicon macOS) opens on **Graph**. Click a Ruby expression line or a connected node to follow its operands, inferred types and folded values. Follow a read to its binding or a call to its method result. **Back** retraces your selections. Try the Math sample to see how parentheses change the graph.

Press **5** for the **Model lab**. Change any number or operator and step through both reductions. One uses Ruby precedence; the other forces the left pair to fold first. This experiment uses the compiler on the displayed expressions, independently of the open file.

Keys **1–6** select `--stage tokens`, `tree`, `types`, `blood`, `model` or `graph`. `--png` renders the selected view offscreen into an existing directory. The terminal command works without a display. Both inspect source without running it. A failed stage leaves earlier stages visible.

The compiler model uses Blood's `verify` library to exhaustively compare parsing and folding against an independent sum-of-products evaluator. It covers all 628 expressions with one to three literals from `-1, 0, 1, 2` joined by `+`, `-` or `*` without parentheses. The verdict applies to this finite grammar, not to the open file or the entire compiler.

## Ruby subset

- Top-level `puts` with zero or one argument, assignments, blank lines and `#` comments.
- Decimal signed 64-bit integers, `+`, `-`, `*`, `%`, parentheses, and integer comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`). Literal arithmetic is checked and folded during compilation.
- Nested `while` and `until` loops with boolean conditions. Initialize loop-carried locals before the loop. Both locals and indexed elements support `+=`, `-=`, `*=` and `%=`.
- Dense integer arrays: `[]`, `[1, 2]`, `Array.new(count, value)`, `a[i]`, `a[i] = value`, `a << value`, `a.push(value)`, `.length` and `.size`. Negative indices count from the end. Assigning at the length appends. Out-of-range reads and sparse writes trap rather than producing `nil`.
- Single- and double-quoted UTF-8 strings without escapes or Ruby interpolation.
- Top-level `def` with parenthesized parameters and calls. Define methods before calling them. Self-recursion is supported.
- Methods can assign locals before their result expression. Results can use `if`/`else`/`end` with a boolean condition, an implicit return, explicit `return`, or a `return value if condition` guard.

Each parameter and result has one concrete type: integer, boolean, string or integer array. Array assignments and method calls share the same mutable array. Arrays live until program exit; allocating fresh arrays repeatedly in a loop retains them. There is no dynamic dispatch, arbitrary-precision arithmetic or garbage collection.

## Loop and array benchmarks

`bench/loop.rb` runs four million dependent integer updates. `bench/arrays.rb` grows a 500,000-element array and updates and sums it six times. Compile each file once, then time the executables separately from compilation. For example, with Spinel, Ruby and Hyperfine on `PATH`:

```sh
nix build
mkdir -p build
for name in loop arrays; do
  file=bench/$name.rb
  ./result/bin/hgb "$file" -o build/hgb-$name
  spinel "$file" -o build/spinel-$name
  hyperfine -N --warmup 2 --runs 10 "build/hgb-$name" "build/spinel-$name" "ruby $file" "ruby --yjit $file"
done
```

## Develop

The Nix flake pins Blood 0.0.20, its standard library and the matching package sources for Apple Silicon macOS and x86-64 or arm64 Linux. Run `nix develop` from the repository root. It populates the ignored `pkg/` directory for `workspace.blood`; no global install or separate package fetch is needed. The compiler uses `verify`; only the viewer depends on `ui` and `ui.app`.

```sh
nix develop
blood test
blood check
blood lint
blood build hgb.main -o hgb
./hgb examples/fib.rb -o fib
./fib
```

`nix build` packages the compiler with its Blood toolchain. `nix flake check` runs the Blood tests and checks native output. See the [Blood skill](https://github.com/anomalyco/blood/blob/v0.0.20/skills/blood/SKILL.md) or `blood guide` for language help.
