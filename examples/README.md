# Examples

Small Ruby inputs for hgb:

```sh
./hgb examples/fib.rb -o fib
./fib
./hgb examples/fib.rb
./hgb --check examples/typed.rb
```

- `hello.rb` — basic output and arithmetic.
- `fib.rb` — recursive Fibonacci.
- `arrays.rb` — append an order and total the quantities with a `sum` block.
- `typed.rb` — `#:` type annotations.

`tools/check.sh` smoke-tests these examples (build/run or `--diff`/`--check`).
