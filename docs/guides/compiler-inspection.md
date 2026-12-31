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

## Review a change without running it

[Open Visibility](https://hgb.dev/#visibility) to compare **Shared cart**. Both revisions return 3. Removing `.dup` also adds the gift to the caller’s cart. The paired previews highlight the edit; choose either one to edit its Ruby. Change compiler views without changing examples, or select a fact to find its source line. **Use after as baseline** copies After to Before so you can try a new edit. Example explanations disappear as soon as you change the code. The compiler checks it locally without running Ruby.

```sh
hgb --inspect after.rb --ownership
hgb --inspect after.rb --effects
hgb --semantic-diff before.rb after.rb
```

In the native viewer, press **O** for Ownership Vision, **E** for Effect Map, **D** for Semantic Diff, or **8** for optimization decisions. Select a row to highlight its source. Removed rows show Before; added rows show After. Try the built-in **Cart** example or open a pair:

```sh
hgb-viewer --stage ownership
hgb-viewer after.rb --stage effects
hgb-viewer after.rb --before before.rb
```

An **unlinked** method has no static call path from this file’s entry point. Check external callers before deleting it. The **Optimizations** tab in the browser shows the folded values and inline expressions behind `hgb --inspect after.rb --optimizations`; click a rewrite to find its source line. These counts don’t predict a speedup.

- **Ownership Vision** follows typed Ruby bindings, arguments, returns and writes. An alias shares storage; `dup` makes a shallow copy. A write through a stable local can point back to its source. Conditional reassignment can hide that relationship. This is not a proof of unique ownership or a count of Blood moves or allocations.
- **Effect Map** shows potential mutations, I/O, explicit raises, global access, argument reads, clock and scheduling operations. It gives one static call route per method, not an execution trace. Unlinked methods are still checked. Both arms are included; use `--proof` for reachability.
- **Semantic Diff** compares ordered compiler facts by method after constant folding. Spacing, comments and source line numbers don't determine a match. A changed operation appears as a removal and an addition; renames and changes to synthesized temporaries can also appear. No reported changes does **not** prove equivalence. Both versions must pass hgb's single-file type check. Unlike `--diff`, this command never executes either program.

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

**Excluded** means the exhaustive model could not reach that outcome. It starts main and every method independently. Zero is truthy. A possible outcome is not a witness that any particular input reaches it. An incomplete search proves no exclusions.

### Follow a guard

```ruby
def price(n)
  return 0 if n.nil?
  return 1 if n.nil?
  2
end
puts price(3)
```

`hgb --proof price.rb` puts the impossible outcome first: line 3 cannot return `1`. A nil input already returned at line 2. This holds independently of the `price(3)` call. The compiler remembers two recent local guards or known assignments, distinguishes `false` from `nil`, and forgets a fact on reassignment. For locals assigned integer literals or `ARGV[...].to_i`, and for parameters declared `Integer`, it also narrows an integer range through comparisons such as `x == 0` or `x > 0`; other values stay unknown. Other guards can displace them. Unknown tests allow both paths. Calls are not evaluated.

```sh
hgb --proof price.rb --dot | dot -Tsvg > price.svg
```

The compiler exports one fork per decision. A dashed coral edge marks an impossible outcome. Each fork stands alone; their order is not an execution trace. The compiler produces DOT without Ruby or Prism. Graphviz is only needed to render it.

`--inspect` and the viewer’s **Proof** tab use the same analysis. The command prints plain text when redirected or when `NO_COLOR` is set. For Rails syntax outside the AOT subset, use [`hgb --proof PATH --flow`](rails.md#trace-a-local-value-without-booting-rails). That mode requires Ruby with Prism for parsing and does not claim an AOT type check.

For a [linked project](ruby-projects.md#find-impossible-branches-across-files), use `hgb run DIR --proof` or `hgb run ENTRY.rb --proof --excluded`. Unlike `hgb --proof FILE.rb`, these commands follow static `require_relative` dependencies and show the original Ruby method names and locations. The tree groups sites by method, not by execution order. Its leaves are outcomes of one decision, not whole program traces: a short circuit can evaluate or skip its right side, and a loop test can enter the body or exit. An excluded loop-test exit does not rule out `break`. `--excluded` hides possible leaves, not type errors.

For **trusted** code, `hgb run price.rb --runtime blood --trace` executes the interpreter and reports observed statement guards to stderr, once per outcome per loaded source line. `while skipped` can mean zero iterations or a later loop exit. Native methods and cached recurrence results do not synthesize branch events. Absence from a trace is not a proof.

## Review a directory in CI or an editor

From the repository root, pass a relative path so annotations point into the checkout:

```sh
hgb audit lib --sarif > hgb.sarif
```

Open `hgb.sarif` in a SARIF 2.1.0 viewer. In CI, save the report even on a nonzero exit and preserve the command's status. An **error** means the AOT front end rejected a file (exit 1); a **warning** means analysis was incomplete (exit 2, also used for no Ruby files). A **note** marks an impossible outcome and does not fail the audit. Use `hgb --proof FILE.rb` to inspect the guard.

Each file is checked independently without executing it or following dependencies. `--json` gives the per-file report instead of SARIF. JSON columns count UTF-8 bytes; SARIF columns count Unicode code points, both starting at one.

## What the model lab proves

The compiler model uses Blood's `verify` library to exhaustively compare parsing and folding against an independent sum-of-products evaluator. It covers all 628 expressions with one to three literals from `-1, 0, 1, 2` joined by `+`, `-` or `*` without parentheses. The verdict applies to this finite grammar, not to the open file or the entire compiler.
