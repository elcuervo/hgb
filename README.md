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

## Ruby subset

- Top-level `puts` with zero or one argument, assignments, blank lines and `#` comments.
- Decimal signed 64-bit integers, `+`, `-`, `*`, parentheses, and integer comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`). Literal arithmetic is checked and folded during compilation.
- Single- and double-quoted UTF-8 strings without escapes or Ruby interpolation.
- Top-level `def` with parenthesized parameters and calls. Define methods before calling them. Self-recursion is supported.
- Methods can assign locals before their result expression. Results can use `if`/`else`/`end` with a boolean condition, an implicit return, explicit `return`, or a `return value if condition` guard.

Each parameter and result must resolve to a single integer, boolean or string type. There is no dynamic dispatch, arbitrary-precision arithmetic, or Ruby object runtime.

## Develop

The Nix flake pins Blood 0.0.20 and its standard library for Apple Silicon macOS and x86-64 or arm64 Linux.

```sh
nix develop
blood test
blood check
blood lint
blood build -o hgb
./hgb examples/fib.rb -o fib
./fib
```

`nix build` packages the compiler with its Blood toolchain. `nix flake check` runs the Blood tests and checks native output. See the [Blood skill](https://github.com/anomalyco/blood/blob/v0.0.20/skills/blood/SKILL.md) or `blood guide` for language help.
