# Inspect or isolate an optimization

```sh
./hgb --inspect bench/programs/arrays.rb --optimizations
./hgb bench/programs/arrays.rb --passes none -o baseline
./hgb bench/programs/arrays.rb --passes reserve,bounds,forward -o optimized
./hgb --diff bench/programs/arrays.rb --bisect build/repro
```

`--passes` takes `all` (default), `none`, or a comma-separated subset of `reserve`, `bounds`, `forward`, `remainder`, `recursion`, `values`, `local`, `reduction`, `arena`. `recursion` tabulates small proven domains of additive recurrences and caches recursive visitors when neither their receiver nor their arguments can change. `reduction` can reuse a nonnegative sum over an immutable linked chain when the same head is traversed again. `values` passes immutable scalar objects by value. `forward` can combine a hash deletion and matching reinsertion into one order-preserving operation. `local` keeps unaliased lookup keys out of the buffer pool, reuses owned string accumulators and reclaims non-escaping filled or split arrays at scope exit. `arena` reuses loop-local storage when references cannot escape. In eligible rendering loops, it also reclaims temporary objects and buffers after each iteration unless an older array retains a handle.

`local` also emits simple scalar trees directly at their use. Compare `./hgb FILE.rb --passes none` with `./hgb FILE.rb --passes local` to see the difference in generated Blood. For example, `(n + 1) * 7` can be returned without a temporary per operand or operator. Grouping and checked arithmetic are preserved. Calls with effects, numeric conversions, guarded output and specialized operations can still require temporaries.

For string-heavy programs, look for these decisions in `--inspect --optimizations`:

- **`reserve`** counts UTF-8 bytes in a `<<` chain of literals and immutable text reads. For an append-only helper called by `each` or `each_with_index`, it can reserve the minimum literal bytes per row. Hints above 8 MiB are skipped. The loop and all bounds checks still run.
- **`local`** writes decimal integers, scalar interpolation and simple literal `gsub` replacements directly to a buffer. It evaluates interpolation arguments before writing. An interpolated buffer that could alias the destination, a wide integer or a replacement with backreferences keeps its normal conversion. Small constant repetitions inside interpolation can go straight into the final string.
- **`local`** can also borrow immutable text for a method call and transfer a completed initializer's text into the object. A retained field still owns its string.

Compare `--passes reserve`, `--passes local` and `--passes none` to isolate these decisions. The generated runtime's integer output and collection layout are shared across pass configurations.

`--diff FILE [--bisect NEW_DIRECTORY] [-- ARGS...]` compares one snapshot with CRuby. A mismatch saves the snapshot, invocation and decision log when bisection is requested. If the zero-pass baseline agrees, bisection identifies adjacent passing and failing prefixes. Rerun those limits to confirm: nondeterminism or interacting passes can produce multiple boundaries. Use only trusted, deterministic, side-effect-free inputs; generated executables can be run more than once. See [Optimization history](../history/optimizations.md) for raw measurements.
