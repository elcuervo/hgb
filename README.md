# bruby

A small Ruby-to-C compiler written in [Blood](https://github.com/anomalyco/blood). The resulting executable uses libc, not a Ruby runtime.

## Run the example

With Nix flakes enabled:

```sh
nix develop
mkdir -p build
blood run -- examples/hello.rb > build/hello.c
clang -std=c11 build/hello.c -o build/hello
./build/hello
```

Expected output:

```text
Hello from bruby!
42
```

The flake supplies Blood 0.0.20, its precompiled standard library and Clang on Apple Silicon macOS and x86-64 or arm64 Linux. No global Blood install is needed.

## Ruby subset

One `puts` per line, with zero or one argument. Blank lines and `#` comments are allowed. Arguments can be single- or double-quoted UTF-8 strings without escapes or interpolation, or decimal integers with `+`, `-` and `*`. The compiler folds arithmetic using checked signed 64-bit integers. No variables, parentheses or other Ruby statements yet.

`bruby FILE.rb` writes C to stdout. Unsupported syntax produces a diagnostic on stderr with a line and byte column, and no partial C output.

## Develop

In `nix develop`, use `blood test` while editing, then `blood check`, `blood lint` and `blood build -o bruby`. See the [Blood skill](https://github.com/anomalyco/blood/blob/v0.0.20/skills/blood/SKILL.md) or `blood guide` for language help.

From outside the shell, `nix build` creates `result/bin/bruby`, `nix run . -- examples/hello.rb` prints C, and `nix flake check` runs the Blood checks and compiles and runs the example.
