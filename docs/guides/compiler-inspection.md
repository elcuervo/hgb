# Inspect the compiler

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
