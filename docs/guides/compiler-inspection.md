# Inspect the compiler

```sh
nix run .#viewer -- examples/arrays.rb
mkdir -p build
nix run .#viewer -- examples/fib.rb --stage types --png build/fib.png
nix run . -- --inspect examples/fib.rb --optimizations
nix run . -- --proof examples/fib.rb
```

The native viewer (Apple Silicon macOS) opens on **Graph**, or **Proof** if compilation failed. Click a Ruby line or a connected node to follow its inputs, inferred types and folded values. Follow a read to its binding or a call to its method result. **Back** retraces your selections. An **inline** node shows the exact Blood expression emitted at its use. **Passes** lists the compiler decisions and source positions. Folded and inline counts can overlap; neither measures heap allocations.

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

Press **5** for the **Model lab**. The highlight marks the pair that folds first. Change any number or operator and step through both reductions. One uses Ruby precedence; the other forces the left pair to fold first. This experiment uses the compiler on the displayed expressions, independently of the open file.

Press **8** for **Passes**. Select a numbered tile to locate its token in Ruby and see the folded value or emitted Blood. Gold marks folded nodes, coral marks other inline nodes. Select the left side of the arrow to open that node in **Graph**.

Keys **1–8** select `--stage tokens`, `tree`, `types`, `blood`, `model`, `graph`, `proof` or `passes`. `--png` renders the selected view offscreen into an existing directory. The terminal command works without a display. Neither inspection mode executes Ruby. A failed stage leaves earlier stages visible.

## Is a path impossible, or just unobserved?

Select **Failure** or save this as `price.rb` and run `hgb --proof price.rb`:

```ruby
#: (Integer) -> Integer
def price(n)
  if 2 * 3 < 7
    n * 7
  else
    "free"
  end
end
puts price(3)
```

Blood `verify` explores a finite control-flow model after folding. Here `6 < 7` excludes the false arm. The **separate AOT type check** still rejects `"free"` on line 6: the method promises `Integer`. The command prints both results, points at the failing value and exits nonzero. Change `"free"` to `0` and inspect again. A parse or folding failure prevents the path check.

**Excluded** means the exhaustive model could not reach that outcome. It starts main and every method independently, treats reads and calls conservatively and allows both outcomes for unknown conditions. Zero is truthy. A possible outcome is not a witness that any particular input reaches it. An incomplete search proves no exclusions.

For **trusted** code, `hgb run price.rb --runtime blood --trace` executes the interpreter and reports observed statement guards to stderr, once per outcome per loaded source line. `while skipped` can mean zero iterations or a later loop exit. Native methods and cached recurrence results do not synthesize branch events. Absence from a trace is not a proof.

## What the model lab proves

The compiler model uses Blood's `verify` library to exhaustively compare parsing and folding against an independent sum-of-products evaluator. It covers all 628 expressions with one to three literals from `-1, 0, 1, 2` joined by `+`, `-` or `*` without parentheses. The verdict applies to this finite grammar, not to the open file or the entire compiler.
