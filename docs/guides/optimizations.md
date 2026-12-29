# Inspect or isolate an optimization

```sh
./hgb --inspect bench/programs/arrays.rb --optimizations
./hgb bench/programs/arrays.rb --passes none -o baseline
./hgb bench/programs/arrays.rb --passes reserve,bounds,forward -o optimized
./hgb --diff bench/programs/arrays.rb --bisect build/repro
```

`--passes` takes `all` (default), `none`, or a comma-separated subset of `reserve`, `bounds`, `forward`, `remainder`, `recursion`, `values`, `local`, `reduction`, `arena`. `recursion` tabulates small proven domains of additive recurrences and caches recursive visitors when neither their receiver nor their arguments can change. `reduction` can reuse a nonnegative sum over an immutable linked chain when the same head is traversed again. `values` passes immutable scalar objects by value. `forward` can combine a hash deletion and matching reinsertion into one order-preserving operation. `local` keeps unaliased lookup keys out of the buffer pool, reuses owned string accumulators and reclaims non-escaping filled or split arrays at scope exit. `arena` reuses loop-local object pools only after proving no pointer escapes.

`--diff FILE [--bisect NEW_DIRECTORY] [-- ARGS...]` compares one snapshot with CRuby. A mismatch saves the snapshot, invocation and decision log when bisection is requested. If the zero-pass baseline agrees, bisection identifies adjacent passing and failing prefixes. Rerun those limits to confirm: nondeterminism or interacting passes can produce multiple boundaries. Use only trusted, deterministic, side-effect-free inputs; generated executables can be run more than once. See [Optimization history](../history/optimizations.md) for raw measurements.
