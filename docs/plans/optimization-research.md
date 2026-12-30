# hgb optimization research: 50 niche, unexplored, and novel directions

Status: research and decisions, 2026-12-30. The numbered briefs below are proposals, not measured results. The decisions here supersede their implementation sketches. See the [pass guide](../guides/optimizations.md) for actual controls.

## Purpose

Collect 50 independent research briefs on niche, unexplored, or novel optimizations for hgb: an experimental ahead-of-time Ruby compiler written in Blood, with a type checker, optimization passes, Blood-source emitter, native/WASM/cdylib targets, a Blood-only interpreter, profile-built workers, a native viewer, a WASM web demo, and a CRuby/JRuby Rails bridge.

## Council decision: optimize existing native programs first

Choose work that removes a specific cost without changing the accepted Ruby subset. The three reviewers agreed on the boundaries after two rounds, not on which idea would save the most time. The ordering below favors a small correctness surface over speculative reach.

| Priority | Brief | Decision and evidence required |
| --- | --- | --- |
| 1 | 13 + the escape facts from 21 | Reuse the field-method borrowing convention for one object argument. Prove read-only use through helper calls; keep ordinary handles on escape, mutation through a helper or an unresolved cycle. Look for fewer pool insertions and lower peak memory. No partial materialization across branches. |
| 2 | 02, shared with 08 | Narrow dispatch inside a proven class test in the tagged AOT backend. Preserve generic behavior after a possible reassignment and retain missing-method traps. Count eliminated dispatch arms, not just tests in the source. Do not change the interpreter's dynamic method lookup or add a second object type system. |
| 3 | 06 | Inline only when an existing optimization can consume the result. Match a helper's checked expression at the range reduction instead of rewriting Ruby before inference. Unused branches still type-check, and other call-sensitive passes still see the original calls. Check that the loop disappears without duplicating the helper body. |
| Hold | Rest of 21 | An argument that does not escape is not proof that a call is pure or total. Require another concrete consumer before sharing broader effects. Fresh mutable results, checked arithmetic, zero-trip loops and divergence all limit reuse. Keep `--effects` a report of possible effects. |
| Defer | 07 | Declaration staging changes language coverage, not the cost of the current hybrid Rails service. Rails and gems still run on CRuby or JRuby. Require a concrete standalone fixture and exact semantics with source-positioned rejection before adding syntax. |

Two premises in the briefs need qualification. Closed dispatch fixes call targets, not aliasing. Likewise, exposing a helper body can **prevent** an optimization that matches a call. Keep the original program whenever the local proof fails. Check both accepted and refused forms against the [optimization acceptance criteria](compiler-optimizations.md#acceptance-criteria-for-future-changes); do not extrapolate from a microbenchmark to the full corpus.

## Measurements for the selected changes

Native AOT at `98eaa31ef5`, Apple M5 Pro, macOS 27.3.1 arm64, Blood 0.0.28, Clang 21.1.8, CRuby 4.0.10 and Hyperfine 2.0.0. Each row compares **pass settings on the same compiler**, not two releases. The other optional passes were off. Each binary matched CRuby on stdout, stderr and successful exit before timing. Three warmups and 15 launches per binary, then repeat in reverse order. Medians pool the 30 launches per binary, including startup but excluding compilation.

| Input | `--passes` baseline → candidate | Wall ms | Peak RSS bytes | Generated Blood bytes |
| --- | --- | ---: | ---: | ---: |
| 500,000 temporary boxes | `none` → `values` | 1.848 → 1.327 | 9,158,656 → 1,769,472 | 3,062 → 2,824 |
| 300,000 tagged visits | `none` → `dispatch` | 1.628 → 1.370 | 1,785,856 → 1,785,856 | 26,897 → 26,696 |
| 3,000,000 range terms | `reduction` → `reduction,inline` | 2.486 → 1.164 | 1,769,472 → 1,785,856 | 2,160 → 1,700 |

- **Boxes:** the loop no longer inserts a `Box` into the pool. This comparison isolates `values` as a whole, not just the new analysis; it does not measure the default `arena` policy.
- **Visits:** two three-arm matches became one direct call and a two-arm match. **Timing inconclusive:** baseline → candidate was 1.948 → 1.336 ms in the first order but 1.361 → 1.371 ms in the reverse order.
- **Range:** the loop and its helper calls became one checked addition of 8,999,997. This is not a measurement of ordinary method-call overhead. Peak RSS rose by 16,384 bytes.
- **Executables:** unchanged within each pair (151,827 bytes for boxes and range; 151,843 for visits). Median size 151,827 bytes and combined size 455,497 bytes for each configuration. No whole-corpus or compile-time conclusion follows.

<details>
<summary>Reproduce the three trusted inputs</summary>

Save each snippet separately in a fresh private directory. Use the argument shown for both CRuby and the compiled binary. For each setting, build once with `hgb FILE.rb --passes LIST -o EXE`. Compare exit status and both streams with `ruby --disable-gems --enable-frozen-string-literal FILE.rb` before using `hyperfine -N --warmup 3 --runs 15` in both orders. Do not run untrusted inputs.

Boxes, argument `500000`:

```ruby
Box = Struct.new(:n)
def read_n(box)
  box.n
end
def twice(box)
  read_n(box) * 2
end
n = ARGV[0].to_i
i = 0
total = 0
while i < n
  item = Box.new(i)
  total += twice(item)
  i += 1
end
puts total
```

Visits, no argument:

```ruby
class First
  def initialize(n); @value = n; end
  def score(a, b); @value + a - b; end
end
class Second
  def score(a, b); a + b; end
end
class Third
  def score(a, b); a * b; end
end
def visit(x)
  case x
  when First then x.score(5, 2)
  when Second, Third then x.score(3, 4)
  else 0
  end
end
items = [First.new(10), Second.new, Third.new, nil]
i = 0
total = 0
while i < 300000
  total += visit(items[i % 4])
  i += 1
end
puts total
```

Range, argument `1`:

```ruby
def bucket(n)
  n % 7
end
total = ARGV[0].to_i
(1..3000000).each { |i| total += bucket(i) }
puts total
```

</details>

## Method

- 50 parallel read-only research agents each investigated one assigned topic.
- Agents inspected the hgb repository where relevant and browsed the web for primary documents: papers, official docs, compiler/runtime source, and engineering write-ups.
- Each brief follows the same structure: mechanism, why hgb/novelty, implementation sketch, prior art/evidence, risks and verification, impact/effort, open questions, and sources.
- Existing implemented optimizations were excluded as direct re-proposals. The current pass set is documented in `docs/plans/compiler-optimizations.md` and `src/passes/`.
- One agent split its string/encoding assignment into three related briefs, so section 10 contains sub-briefs 10.1 and 10.2. Total: 50 top-level sections and 52 briefs.
- Structural check: 50 top-level sections (52 briefs), 284 source links (252 unique URLs), and all required headings present. Links were checked syntactically and counted; not every URL was independently re-fetched.

## Evidence and limits

- Each section separates observed/sourced claims from `[inference]` where the agent marked them.
- The original research and council were static reviews. Impact and effort estimates in the numbered briefs are judgments, not hgb measurements.
- Some agents reported web-search provider rate limits and fell back to directly fetched primary documents; citations reflect what those agents actually consulted.
- hgb's Ruby subset, single-signature inference, fixed class layouts, explicit numeric checks, and fail-closed unsupported-construct policy constrain every proposal. Treat "guarded fallback to the ordinary path" as a requirement, not an optional detail.

## Coverage map

| Cluster | Sections |
| --- | --- |
| Dynamic semantics, dispatch, specialization | 01–12 |
| Memory, allocation, GC, and startup data | 13–19 |
| Static analysis, proofs, and validation | 20–27 |
| Rails and framework specialization | 28–34 |
| Compiler and build performance | 35–40 |
| Backend, WASM, host, hardware, concurrency | 41–45 |
| Profiles, viewer, synthesis, Enumerable, verification | 46–50 |

## Section index

| # | Topic | Sources |
| --- | --- | ---: |
| 01 | Guarded loop OSR with deopt snapshots | 4 |
| 02 | Sealed-world class sets and guarded devirtualization for tagged visitors | 5 |
| 03 | Closed-world class-id dispatch stubs and epoch-guarded PICs | 5 |
| 04 | Literal-argument specialization and constructor partial evaluation | 5 |
| 05 | Escape-tiered block defunctionalization and yield cloning | 5 |
| 06 | Inlining heuristics for Ruby AOT | 5 |
| 07 | Compile-time staging of declaration metaprogramming | 4 |
| 08 | Closed object-union narrowing instead of whole-program `Cell` fallback | 6 |
| 09 | Range-proved numeric guards and div/mod strength reduction | 9 |
| 10 | Frozen literal folding and canonicalization | 4 |
| 10.1 | Span-backed Text and flattened `+` chains | 3 |
| 10.2 | Memoized ASCII/encoding facts | 4 |
| 11 | Ordered constant-key hash shapes | 5 |
| 12 | Table-driven non-local exits and unwind-free hot regions | 4 |
| 13 | Interprocedural Partial Escape Analysis for Stack Objects | 4 |
| 14 | Region summaries with copy-out promotion and free-list reclamation | 5 |
| 15 | Deferred RC across region boundaries, restricted to acyclic class SCCs | 5 |
| 16 | Static heap sizing and reclaim-bookkeeping elision for one-shot programs | 5 |
| 17 | Stack-of-regions across calls: per-frame escape marks, recursion-safe reclamation, and shared-root worker arenas | 4 |
| 18 | Immutable literal bank with proof-gated sharing and selective COW | 4 |
| 19 | Build-time frozen constants and pre-parsed interpreter images | 5 |
| 20 | Points-to and alias analysis for Ruby references and mutable objects | 4 |
| 21 | Effect and purity analysis with interprocedural summaries | 6 |
| 22 | Whole-program dead method, class, and runtime-helper elimination with dynamic guards | 6 |
| 23 | Proof-cone trace partitioning with relational loop widening | 5 |
| 24 | Sealed literal-dispatch graph | 5 |
| 25 | Digest-gated summary cache for incremental, parallel analysis | 5 |
| 26 | Bounded typed e-graphs over emission plans | 5 |
| 27 | Pass-local translation validation and interaction fuzzing | 4 |
| 28 | Rails route and controller specialization | 5 |
| 29 | Preload-certified row slabs for ActiveRecord reads | 5 |
| 30 | Template IR with escape elision and partial inlining | 7 |
| 31 | Shape-specialized JSON writers with folded Rails formatters | 6 |
| 32 | Static Rails boot graph: Zeitwerk closure, eager/lazy partition, and precomputed asset/route tables | 6 |
| 33 | Packed-Slab and Borrowed-String ABI for the Rails Native Bridge | 6 |
| 34 | Rails DSL/Macro Fact Extraction | 5 |
| 35 | Interned atoms with flat operand spans for hgb's front end | 5 |
| 36 | Isolated parallel compile units with deterministic joins | 4 |
| 37 | Split-phase content-addressed cache with semantic dependency manifests | 4 |
| 38 | Lexer/parser optimization and Prism integration | 4 |
| 39 | Trap-aware SCCP, GVN, DSE and emitter peepholes | 5 |
| 40 | Content-addressed, profile-aware build graph for native executables | 6 |
| 41 | JSPI stack switching with one shared streamed Module | 5 |
| 42 | Borrowed-view ABI and host-op specialization | 8 |
| 43 | Startup and runtime initialization optimization | 4 |
| 44 | Dense numeric loop versioning for SIMD | 5 |
| 45 | Frozen-prefix worker arenas, not lock elision | 6 |
| 46 | Sampled branch/edge profiles as portable source-level PGO hints | 5 |
| 47 | Incremental method-fact delta stream shared by viewer and browser worker | 6 |
| 48 | Offline superoptimized peephole tables for hgb's checked integer DAGs | 5 |
| 49 | Eager closure-free fusion of `map` value-block pipelines | 6 |
| 50 | Proof-Carrying Optimization Facts | 4 |

## Overlap notes for the downstream model

- **Memory and alias precision:** 13–17 and 20–21 overlap on escape analysis, region summaries, reference counting, and points-to/effect facts. They are intentionally separate lenses; merge shared analysis infrastructure first.
- **Synthesis and validation:** 26 and 48 both explore e-graphs/superoptimization; 27 and 50 both explore verification and proof-carrying decisions.
- **Rails surface:** 28–34 split routing/controllers, ActiveRecord, views, serialization, boot/autoloading, native bridge ABI, and DSL facts.
- **Compiler performance:** 35–38 overlap on front-end data structures, parallel units, incremental caching, and parser/Prism reuse.
- **Backend and platform:** 40–45 overlap on LTO/PGO/BOLT, WASM, FFI, startup, SIMD/ISA, and concurrency.
- **Profile and tooling feedback:** 46–47 and 50 connect runtime profiles, viewer deltas, and proof facts; they can share one fact/profile schema.

---

## 01 — Guarded loop OSR with deopt snapshots

**Mechanism.** Emit guarded native loop regions for existing one-signature methods, entered on-stack at loop headers and left through explicit deopt points. Guards check runtime tags/shapes of live slots and unbox values inside the region; failure reconstructs the generic frame (`Tagged` or interpreter `Value`) and resumes at that instruction. The method signature is unchanged; speculation only refines internal representation.

**Why hgb / novelty.** `Type.Poly` is a static `Tagged` union produced from `is_a?` demand (`src/check/poly.blood:5-17`, `src/emit/compiler.blood:386-400`), so polymorphic slots box and re-test rather than speculate. hgb already has half the pieces: `src/runtime/runtime_loop.blood:1-6,269-390` enters an interpreted `RubyLoop` after one back-edge with entry guards, and `src/profile/profile_emit.blood:88-96` emits native integer workers that only guard in the prologue, falling back via `ShapeMiss` (`src/profile/profile.blood:92-150`). Existing pass guards (`src/passes/optimize.blood:50-68`, `modular_fold.blood`, `affine.blood`) use inline fallback loops; none does mid-body deopt or native OSR for inferred type/shape guards.

**Implementation sketch.**
- Reuse `RubyLoop`/`MethodExit` as shared register and continuation IR; add `OsrPlan` (header pc, live slots, expected tags/class, source-version hash).
- Trigger in `run_register_loop` after a back-edge budget; call the loop worker with current `Value` locals. Header guard miss keeps interpreting and cools the site.
- Return `NativeResult::Deopt { pc, values }` on mid-loop failure; restore `RubyVm`/`RubyLoop` registers and resume at `pc` without replaying effects. Limit first version to pure scalar loops; array/object writes stay interpreted.
- For pure AOT, target a shared generic twin loop (same signature, `Tagged`/checked) instead of duplicated fallback code; reuse `profile_bind` source/version checks.

**Prior art / evidence.**
- WebKit: OSR exit is deoptimization; hoisting type checks into guarded OSR regions removes rechecks; OSR entry is limited to hot loop headers because other entries pessimise merges.
- V8: OSR triggers at `JumpLoop` back-edges with per-loop OSR code and an interrupt budget; Maglev-to-TurboFan OSR deoptimizes to an Ignition frame first.
- V8 deopt and Graal IR: frame translations map unboxed registers back to interpreter slots; floating `Guard` nodes use `FrameState` at state splits, with 49.7% guard coalescing in DaCapo. `[inference]` hgb's explicit handles simplify snapshots, but array aliasing constrains guard placement.

**Risks and verification.**
- Never deopt after unlogged array/field writes; `runtime_loop.blood` notes array aliasing. Differentially test against CRuby, `test/language/poly.rb`, `test/scripts/profile.sh`, and `--diff`.
- Stale definitions/aliases: reuse `profile_bind`'s version and source equality checks.
- Snapshot completeness: include nested-loop links and live locals; guard misses must never reach `tagged_*` assertions; keep overflow/div-zero as terminal traps.

**Impact / effort.**
- Expected payoff: high for long-running interpreted/profile loops and guarded Poly paths.
- Confidence: medium.
- Rough effort: high (OSR plan, codegen, deopt continuation, tests).

**Open questions.**
- Profile builds only, or pure-AOT generic twins for loops that run long enough?
- Can effectful array loops be admitted with per-iteration commits, or only scalar state first?

**Sources.**
- [Speculation in JavaScriptCore](https://webkit.org/blog/10308/speculation-in-javascriptcore/) — OSR exit makes hoisted type guards sound; OSR entry is restricted to hot loop headers.
- [V8 execution tiers and OSR](https://github.com/v8/v8/blob/main/docs/runtime/tiering.md) — backedge-triggered OSR uses per-loop cached code; Maglev-to-TurboFan OSR deoptimizes first.
- [V8 deoptimization architecture](https://github.com/v8/v8/blob/main/docs/runtime/deoptimization.md) — eager/lazy deopt and frame translations reconstruct interpreter state.
- [An IR for Speculative Optimizations in a Dynamic Compiler](https://lafo.ssw.uni-linz.ac.at/pub/papers/2013_VMIL_GraalIR.pdf) — Guard/FrameState design, anchoring, and coalescing measurements.

Skipped: runtime experiments and codegen runs; findings come from static reading of the cited files and primary docs. Risk: snapshot cost and effect ordering for array writes are unmeasured, so the first implementation should stay scalar-only.

---

## 02 — Sealed-world class sets and guarded devirtualization for tagged visitors

**Mechanism.** hgb classes are implicitly sealed: fixed fields, no inheritance/reopening, one method body (`Layout`, `parser.blood`). `Program.classes` is the complete hierarchy, so CHA is exact lookup. Monomorphic code fixes `Object(c)`; `infer.blood` resolves sends, `compiler.blood:method_id` returns the function, and `compiler_calls.blood`/`compiler_expr.blood` emit direct calls. The `p.visitor` path (`case`/`is_a?` on user classes) bypasses inference: all nodes are `Type.Cell`, `visitor.blood` only checks that some class has the method/arity, and each `Send` emits a `match` over all matching classes. `.IsA` yields Bool, `.Narrow` is a plain read, and `parser_guard` rejects `.Object(_)`, so guards never refine receivers.

**Why hgb / novelty.** Tagged visitors are the remaining megamorphic dispatch; monomorphic identity passes (`value_objects.blood`) do not analyze per-site class sets. Closed classes and global field IDs make interprocedural class-set propagation cheaper than in open-world JITs, with no deoptimization or invalidation.

**Implementation sketch.**
- In `visitor.blood`, add a class-set analysis (bitset plus non-object/unknown state): seed `New(c)` with `{c}`, union locals/fields/containers, propagate parameters and returns over the closed call graph to a fixed point.
- Extend `parser_guard`/`.Narrow` to `.Object(c)`: narrow a stable local to `{c}` on the true branch, subtract it on false (keep unknown conservative); reuse the no-reassignment rule.
- Emit a direct call/field load for singleton sets; for finite sets emit only reachable `match` arms, retaining the trap where a possible class lacks the method/arity. Keep unknown sets generic.
- For singleton classes, destructure `.Object$c(pos)` instead of `base()`/`object_offset` in `visitor_runtime.blood`; optionally prune never-instantiated classes from `Cell`. Gate under a named pass; no ABI/viewer change.

**Prior art / evidence.**
- Dean/Grove/Chambers (ECOOP 1995): CHA over a complete hierarchy devirtualizes single-class receivers; hgb is the closed, no-inheritance case. `[observed]`
- LLVM `WholeProgramDevirt`: fixed-callee devirtualization plus type-test guards/speculative branch funnels; analogous to singleton versus finite/unknown sites. `[observed]`
- Hölzle/Chambers/Ungar (ECOOP 1991): PICs cache multiple targets per site; hgb’s static switch is a compile-time PIC. JEP 409 and YJIT show sealed sets permit exhaustive tests, while dynamic Ruby needs lookup-stability invalidation. `[inference]`

**Risks and verification.**
- Aliasing, container writes and recursion merge class sets; use a fixed point, keep unknown calls unknown, and never narrow past a write. Preserve traps for missing methods/arity and writer return semantics.
- Verify with `test/language/visitors.rb` plus `--diff`/`--passes` cases for guard-narrowed sends, `case` unions with a missing method, and nil/primitive receivers. Not measured: benchmark payoff; no benchmark run. `[inference]`

**Impact / effort.** High payoff on tagged tree-walkers (`bm_tree_walker`), none on ordinary AOT; confidence medium-high; effort medium. `[inference]`

**Open questions.**
- Is context-insensitive flow enough, or will recursive factories/fields collapse to unknown and require call-site sensitivity?
- Should the same class sets let the monomorphic backend compile user-class guards without forcing `Cell`?

**Sources.**
- [Dean, Grove, Chambers 1995](https://link.springer.com/chapter/10.1007/3-540-49538-X_5) — CHA constrains receiver classes and enables direct calls/inlining.
- [LLVM WholeProgramDevirt.cpp](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Transforms/IPO/WholeProgramDevirt.cpp) — fixed-callee devirtualization, type-test guards and speculative modes.
- [Hölzle, Chambers, Ungar 1991](https://link.springer.com/chapter/10.1007/BFb0057013) — PICs serve polymorphic sites and gather receiver types.
- [JEP 409: Sealed Classes](https://openjdk.org/jeps/409) — closed subtype sets enable exhaustive switches and unreachable-type checks.
- [Ruby YJIT invariants.rs](https://github.com/ruby/ruby/blob/master/yjit/src/invariants.rs) — method-lookup assumptions require invalidation in dynamic Ruby.

---

## 03 — Closed-world class-id dispatch stubs and epoch-guarded PICs

**Mechanism.** hgb's AOT path is already monomorphic: `infer_statements.blood` resolves `.Send` to one `method_id`, and `emitter_call` in `src/emit/compiler.blood` emits a direct `aot_symbol` call. A profile-shaped extension would compile heterogeneous sends as a dense `class_id → function` switch (or clone the caller per observed class), hoisting the switch out of loops. Because classes cannot reopen and methods have fixed signatures, no runtime lookup or guard is needed after the class tag is known. The interpreter side needs the opposite: a small per-site polymorphic cache keyed by `(klass, singleton, name, dispatch_version)` plus a flattened per-class method table rebuilt on version bumps, replacing `ruby_resolve`'s 256-slot single-entry table and `ruby_…

**Why hgb / novelty.** Existing passes never touch dispatch: `method_id` assumes a unique `Type.Object(c)`, `emitter_type_test` folds object `is_a?` to a constant, and objects are identified by their per-class pool (`objects.pool$c`), so there is no class word to guard. Existing dispatch code is only the runtime's direct-mapped cache. AOT cannot currently express heterogeneous object receivers; adding a closed-set class tag makes a true PIC unnecessary in native code. Nullability and visibility are separate concerns.

**Implementation sketch.**
- Add an explicit dense `class_id` to tagged object references or retain the pool->class map; emit one dispatch table per polymorphic send from the closed class set.
- Use profile frequencies (`ProfileCall.klass`, `src/profile/profile.blood`) to order cases and decide monomorphic cloning versus a switch; fall back to the existing single-class specialization when the set is unknown.
- In the interpreter, attach a 2–4 entry PIC to each send-site id (parser/line based), include cached misses and a visibility bit, and guard on `dispatch_version`.
- Cache flattened method tables per class under the same version; table entries point to `RubyMethod` slots.
- Recompute tables on `ruby_install_method`, `undef`, `include`/`extend`, and superclass changes; invalidate PIC entries lazily by version.

**Prior art / evidence.**
- Self PICs attach multiple lookup results per call site; missed guards fall through to a lookup and stub attachment ([Hölzle et al. 1991](https://bibliography.selflanguage.org/_static/pics.pdf)).
- V8 guards `Map`s, keeps 1 entry monomorphic, 2–4 polymorphic, then falls back to a megamorphic stub cache ([V8 hidden classes/ICs](https://github.com/v8/v8/blob/main/docs/runtime/hidden-classes-and-ics.md)).
- CacheIR separates guards from stub fields, letting one compiled stub serve many sites ([SpiderMonkey CacheIR](https://source.firefox.dev/docs/js/cacheir.html)).
- qngg's AOT compiler places a constant-shape guard in front of an IC, with misses falling through rather than deoptimizing ([ic_const.go](https://github.com/ironpark/qngg/blob/v0.11.0/aot/internal/baseline/ic_const.go)).

**Risks and verification.**
- Redefinition, `undef`, visibility changes, and side effects during argument evaluation must invalidate guards; `src/runtime/dispatch_tests.blood` already exercises polymorphic sends, inherited undef, and post-argument visibility rechecks.
- Differential-test with CRuby (`--diff`) over class unions and reordering; keep an interpreter fallback for unexpected tags.
- `[inference]` Large megamorphic sets should stay on the generic path; measure before adding tables.

**Impact / effort.** High for interpreter/rails dispatch; moderate for AOT heterogeneous receivers. Confidence medium. Effort medium-high (class tags in emit + runtime table rebuild).

**Open questions.** Should class tags live in `Value.Object` or a side table? Is profile frequency stable enough to order switch cases?

**Sources.**
- https://bibliography.selflanguage.org/_static/pics.pdf — original PIC design with multiple cached lookups per site.
- https://github.com/v8/v8/blob/main/docs/runtime/hidden-classes-and-ics.md — class/map guards, PIC limits, megamorphic fallback.
- https://source.firefox.dev/docs/js/cacheir.html — guard-and-fields stub representation reusable across sites.
- https://github.com/ironpark/qngg/blob/v0.11.0/aot/internal/baseline/ic_const.go — AOT constant-shape fast path ahead of an IC.
- https://arxiv.org/abs/2502.20547 — warning that shaving IC memory accesses did not speed up AOT Hopc on modern x86.

---

## 04 — Literal-argument specialization and constructor partial evaluation

**Mechanism.** After type inference, clone statically resolved methods for literal arguments (`Integer`, `Boolean`, short `Text`) and substitute those literals into the clone. Fold literal branches, comparisons, lengths and arithmetic using the existing checked folding rules, then let existing passes run on the simplified clone. Extend the same idea to constructors: if a constructor call receives literals and the resulting object is local and non-escaping, propagate constant fields to `.Field` reads and scalar-replace the object when all uses are covered. Keep the original method for all other calls.

**Why hgb / novelty.** hgb has one concrete type signature per method and compile-time-resolved `.Call`/`.Send` sites (`src/emit/compiler_functions.blood`, `src/emit/compiler.blood:158-260`). `src/passes/fold.blood` only folds binary expressions with literal integer operands; `src/check/infer.blood` tracks types, nil, signs and `SlotFact.assigned`, but no constant values. `invariant_call.blood` handles only a rigid two-store reduction loop, and `unroll.blood` only unrolls small constant-array `sum`/`count` blocks. No pass clones helpers for constant arguments or specializes `new`/field constants. Literal blocks are already inlined by `parser_yield_call` (`src/syntax/parser_program.blood:647`), so the unexplored part is specializing the yielded-value producer…

**Implementation sketch.**
- Add an opt-in `specialize` pass after `infer`; key clones by `(function, constant-parameter positions/values)` and give each clone the original concrete signature and node types. Never re-infer a clone, preserving hgb's single-signature guarantee.
- Substitution guards: only literal argument nodes, never parameters with `facts[id].assigned`, never mutable arrays/buffers/objects, and respect call evaluation order. Prefer pure/closed methods; budget clone count and clone body size.
- Clone the AST with a node remap, run checked `fold` plus literal `Branch` pruning, and emit clones alongside originals; unmatched calls retain the original symbol.
- For constructors, reuse `ObjectUses`/`value_classes` (`src/emit/value_objects.blood`) escape checks; if a `new` call's fields are literal and reads never escape, fold field reads and drop the allocation. Otherwise keep normal construction.
- Add decision output through `Passes`/`--inspect --optimizations` and isolate with `--passes`; no runtime/viewer change needed.

**Prior art / evidence.**
- Truffle/Graal partial-evaluates an AST interpreter together with runtime specializations, showing practical specialization in dynamic languages (`pldi17-truffle.pdf`).
- LLVM `FunctionSpecialization` clones for constant call-site arguments while tracking code-size growth; GCC IPA-CP discovers functions always invoked with the same constant arguments and clones them.
- weval requests semantics-preserving specialization with constant parameters and propagates them through a worklist; Idris `%static` creates specialized versions for compile-time-known arguments.
- `[inference]` hgb's AOT single-signature design cannot use guarded deoptimization, so only exact literal facts and post-inference clones are safe.

**Risks and verification.** Preserve traps and evaluation order: do not specialize methods with side effects, reassigned parameters, globals, I/O, threads, or wide/float edge values unless folding is exact; always retain the original path. Test `--diff` against CRuby for literal branches, constructor identity/aliasing, overflow and divide-by-zero, plus pass-disabled equivalence and clone-budget limits.

**Impact / effort.** Payoff: removes constant branches/calls and constant object construction in config/flag-heavy Ruby; likely modest on numeric benchmarks. Confidence: medium for clone folding, lower for constructor elimination. Effort: medium (AST remap, constructor escape reuse, pass plumbing).

**Open questions.**
- Should the pass specialize per call site (more code, better folding) or per `(function, constant tuple)` (smaller, enables loop-invariant reuse)?
- Should the first version restrict to integers/booleans to keep string identity and code-size rules trivial?

**Sources.**
- [Practical Partial Evaluation for High-Performance Dynamic Language Runtimes](https://chrisseaton.com/truffleruby/pldi17-truffle/pldi17-truffle.pdf) — Truffle compiles dynamic-language interpreters through partial evaluation and specializations.
- [GraalVM: Partial Evaluation](https://www.graalvm.org/latest/graalvm-as-a-platform/language-implementation-framework/PartialEvaluation) — interpreter specialization with respect to stable program structure.
- [LLVM FunctionSpecialization.cpp](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Transforms/IPO/FunctionSpecialization.cpp) — constant-argument clones governed by size-growth analysis.
- [GCC IPA-CP](https://gnu.googlesource.com/gcc/+/trunk/gcc/ipa-cp.cc) — interprocedural constant propagation and call-site function cloning.
- [Partial Evaluation, Whole-Program Compilation](https://arxiv.org/html/2411.10559) — semantics-preserving constant-argument specialization with a worklist over the program.

Skipped: running hgb/Blood builds or benchmarks; no runtime feasibility check was possible. Risk: constructor scalar replacement must match hgb's existing escape/identity guarantees exactly.

---

## 05 — Escape-tiered block defunctionalization and yield cloning

**Mechanism.** Represent each syntactic block as a compile-time descriptor (block ID, arity, ordered captures). Propagate descriptors through direct calls, clone the callee per block ID (bounded), and rewrite `yield`/`block.call` into direct calls with captures as explicit parameters. Non-escaping blocks then need no closure object: captures stay in locals or existing `arena`/`array_pool` regions; only escaping blocks get a typed closure record (code ID + environment). `&:foo`, `method(:foo)`, and `define_method` lower to the same descriptors and devirtualize when receiver class and arity are fixed.

**Why hgb / novelty.** hgb has no Proc/closure node today. Literal iterator blocks are erased into `While`/`Generate`/`MapRange`/`Builtin` loops (`parser_statement.blood:264-360`), and only a single-tail-`yield` method accepts a literal block, inlined via `Builtin("let")` (`parser_program.blood:632-652`). `compiler_calls.blood:66-125` emits `map/sum/count/sort_by` loops inline; `array_pool.blood` and `arena.blood` track object/array escape, not block-capture escape. `runtime/blocks.blood` is interpreter line-block parsing/load-rescue (`RubyBlock`, `opens_block`, `rescue_load`); `check/features.blood` only resolves `require`. Novelty: closed classes and one concrete signature per method make block sites static, avoiding JIT guards/deopt, and non-escaping clos…

**Implementation sketch.**
- Parse blocks into descriptors (capture slots, parameter slots, body region), retaining current loop lowering as the fast path.
- Extend interprocedural escape/effect analysis (reusing `array_pool`/`arena`) for capture writes, aliases, returns, nested blocks, unknown calls, and nonlocal control flow.
- In `emit`, clone single-block consumers per block ID, lower `yield` to direct calls, flatten read-only captures, pass hidden environment arguments for call-only blocks, and allocate region closures only on heap escape.
- Canonicalize `&:foo`/`method(:foo)`/`define_method`; devirtualize with fixed receiver class/arity, otherwise fall back or reject.
- Expose `block-inline`/`closure-escape` in `--inspect --optimizations`; add pass controls and CRuby differential tests.

**Prior art / evidence.**
- TruffleRuby's “Splitting” clones methods per block/caller identity, giving shared helpers monomorphic, inlinable block copies [observed].
- CRuby's 2017 `getblockparam`/`setblockparam` creates a Proc only when a block parameter is read [observed]; ZJIT PR #20137 inlines block bodies on `invokeblock`, but break/return blocks remain un-inlined [observed].
- MLKit region inference stack-allocates non-escaping closures without GC; Stalin's flow-directed closure conversion uses points-to/escape to eliminate closure slots and indirections [observed].
- Go's escape solver models closures through outlives/address-flow (`solve.go`) [observed].

**Risks and verification.**
- Hard cases: nonlocal `break`/`next`/`return`, `ensure`, shared capture mutation, `equal?`/`object_id`, arity/`lambda?`, and `&:foo` visibility/NoMethodError timing. Start with blocks lacking nonlocal control flow or identity observation; keep current rejection diagnostics.
- Guard on fixed method identity, concrete receivers, and no dynamic `send`/reflection; cap clones and fall back to a region closure or rejection. Read-only research: builds/tests were not run.
- Verify via CRuby differential tests for 0/1/N yields, capture write order, nested blocks, and missing/private `&:foo`; compare allocations and executable size on a focused microbenchmark.

**Impact / effort.** Expected payoff: medium-high for future Proc/block-heavy code `[inference]`; confidence: medium; effort: large.

**Open questions.**
- Generalize arbitrary `yield` sites first, or add Proc/`&:foo` syntax together with escape tiers?
- Can existing arena regions host escaping closures across loop iterations without new lifetime annotations?

Sources:
- [TruffleRuby — Splitting: The Crucial Optimization for Ruby Blocks](https://eregon.me/blog/assets/research/splitting-the-crucial-optimization-for-ruby-blocks.pdf): clones methods per block identity so block dispatch becomes monomorphic and inlinable.
- [CRuby — Lazy Proc allocation for block parameters](https://github.com/ruby/ruby/commit/5ee9513a71): Proc materialization is deferred until the block parameter is accessed or modified.
- [CRuby — ZJIT: Inline block bodies on invokeblock](https://github.com/ruby/ruby/pull/20137): inlines block bodies; break/return blocks remain excluded, motivating direct-jump lowering.
- [Elsman & Hallenberg — An Optimizing Backend for the ML Kit Using a Stack of Regions](https://elsman.com/pdf/backend.pdf): region inference stack-allocates non-escaping closures without GC.
- [Siskind — Flow-Directed Lightweight Closure Conversion](https://www.ccs.neu.edu/~shivers/cs6983/papers/fdlcc.pdf): whole-program flow/escape analysis eliminates closure slots, parent parameters, and indirections.

---

## 06 — Inlining heuristics for Ruby AOT

**Mechanism.** hgb compiles every Ruby method to a direct, monomorphic Blood function (`rb_name` / `method#`) and every call site is statically resolved (`emitter_call` in `src/emit/compiler.blood:158`, `src/emit/compiler_calls.blood`). An AST-level inliner can copy a callee body before `src/emit/` with no guards, no dispatch and no optional-argument prologue, because the checker has already fixed one concrete signature. The useful heuristic is not textbook hotness: hgb programs are launch-time dominated (`docs/performance.md`), so inlining must be call-site prioritized, loop-weighted and capped by executable size rather than aggregate call count.

**Why hgb / novelty.** No general function inliner exists; `invariant_call.blood` and other loop passes explicitly reject calls inside kernels, while `emitter_call` currently only borrows text and folds scalar arguments. Inlining should be treated as an enabler for existing passes: inline a callee only when doing so makes its body visible to `kernel_value`/`invariant_call`, or propagates a literal/shape into an already-specialized field access. This differs from JIT inlining (ZJIT, LLVM CSSPGO), which spends budgets on type/shape profiles; hgb has those facts statically and should spend budget on code size and hot-loop exposure.

**Implementation sketch.**
- Build a call graph after checking; compute a static heat score from loop depth × whether the caller is reachable from `main` and argv-dependent loops.
- Iterate call sites via a priority queue by heat/cost, with per-caller and per-program budgets; never inline `Raise`/`ends_in_raise` callees into callers that do not already raise, because `RubyException` changes the caller's `fails` signature (`src/emit/compiler_functions.blood:118`).
- Inline blocks with their method: literal blocks are already monomorphized through yield/body functions, so treat a block parameter as a hidden callee id and require both to fit the budget.
- Skip recursive cycles unless a recursive call appears once at a leaf and depth budget allows one unroll; reuse the recurrence guard rather than general recursion.
- Emit `--optimizations` decisions with reject reasons and expose pass name `inline` in `PassOptions`.

**Prior art / evidence.**
- Bernstein’s survey catalogues cumulative caller size, callee size, depth, call-count ratios, recursion, always-throw callees, and warns that inlining can block later profitable inlines and increase compile/I-cache cost. [survey]
- ZJIT’s first inliner uses a per-callee threshold plus per-caller HIR budget; later work refined budget estimates and measured compile time and code-region growth (+45.7% code bytes, +91.3% compile time in the sample). [ZJIT PR]
- ZJIT handles optional parameters by selecting the exact JIT-entry block for the call site’s argument count; in hgb arity is resolved before emission, so this cost disappears. [entry commit]
- Go’s inliner combines a size budget, hot-call-site budget expansion and a separate closure-called-once allowance. [Go inl.go] [inference for hgb mapping]

**Risks and verification.** Inlining can grow binaries enough to offset call savings on launch-dominated workloads; validate with `--diff`, `--limit`, generated-size bounds and paired timings on programs with and without loops. Exception/return-order and `break`/`next` effects must preserve Ruby evaluation order; use the existing `ends_in_raise` and ordering checks. Recursive inlining can diverge; cap by depth and require a pure, single-site call.

**Impact / effort.** Expected payoff: high for loop-filled kernels, low for startup programs; confidence: medium-high for pass-unlock value, medium for size heuristic. Rough effort: medium (new pass, cost model, diagnostics, tests).

**Open questions.** Should heat be static loop-depth only, or accepted from an optional `hgb profile` run? Can Blood-level `@inline` attributes replace AST inlining for leaf helpers cheaply?

**Sources:**
- https://bernsteinbear.com/blog/inlining-heuristics/ — survey of real inlining heuristics, trade-offs and dynamic-language context.
- https://github.com/ruby/ruby/pull/16966 — ZJIT method inliner: threshold, budget, recursion and compile-time measurements.
- https://github.com/ruby/ruby/pull/17765 — ZJIT budget-estimation refinement and rejection counts.
- https://github.com/nirvdrum/ruby/commit/acc3586f5b44f65bfd75cc26d2ad41e3ac64a954 — optional-argument entry selection for inlining.
- https://github.com/golang/go/blob/master/src/cmd/compile/internal/inline/inl.go — budget, hot-site and closure heuristics.

---

## 07 — Compile-time staging of declaration metaprogramming

**Mechanism.** Add a hermetic declaration-stage partial evaluator that runs during parsing, before type inference/emission, and turns constant-evaluable `define_method`, `attr_*`, `include`, class-level `class_eval(&block)`, and literal-argument DSL calls into ordinary static `Program` methods. It evaluates only declaration-producing expressions over symbols, strings, integers, booleans, arrays/hashes, conditionals, and fuel-limited calls to pure macro helpers; it emits synthetic AST nodes carrying original source tokens. Any runtime-dependent receiver, argument, block capture, or reflective call is either preserved through the existing dynamic path or rejected with the original file:line:column.

**Why hgb / novelty.** `src/syntax/parser_program.blood` already desugars `attr_*` into `parser_accessor` methods and parses a single-expression, top-level `define_method`, while `parser_class_definition` rejects every other class directive; `parser_module_definition` allows only singleton methods and `src/syntax/parser.blood` rejects instance methods in modules. `src/check/features.blood` resolves `require`/RubyGems features but does no metaprogramming; `src/emit/compiler_functions.blood` emits only `Program.functions`, so staging at parse/check time composes with every existing pass and avoids runtime method tables. `host/rails/extract.rb` statically handles only a narrow `enum` DSL and `host/rails/project.rb` rejects unsupported namespace statements, show…

**Implementation sketch.**
- New `src/syntax/stage.blood`: evaluate a closed declaration subset with a small value domain, immutable environment, fuel counter, and no I/O, env vars, globals, reflection, or `ObjectSpace`.
- Reuse `parser_accessor`/`parser_define_method` to splice generated methods into the current class; record expansion provenance on nodes and symbol/method entries.
- Support `class_eval` with an inline block or literal source string in lexical receiver scope; support `include` only from closed modules without cycles, inheritance, or selector conflicts.
- Specialize `method_missing` only for literal sends on statically concrete locals whose class defines a small pure `method_missing`; otherwise keep a runtime fallback preserving `NoMethodError` and receiver metadata.
- Expose accept/refuse decisions and expansion provenance in `--inspect`; add `--check` refusal fixtures and CRuby differential tests for the accepted subset.

**Prior art / evidence.**
- Keep and Chauhan define safe partial evaluation as known receiver/arguments/block, no shared-state mutation, and all callees safe; they found global interpreter state made most core methods unsafe.
- Seaton shows Truffle/Graal makes `send`, `method_missing`, and `eval` fast through runtime caches and deoptimization; hgb has no deoptimization, so static staging must refuse rather than speculate.
- Hummingbird collects metaprogramming-created signatures at runtime and type-checks bodies just-in-time; still requires runtime metaprogramming rather than AOT staging.
- Static-refactoring work targets replacing dynamic Ruby class/method construction with static forms; hgb needs this during compilation, not as an external refactoring. `[inference]`

**Risks and verification.** Constant lookup, visibility, evaluation order, and backtraces can differ from Ruby; restrict macros and preserve origin tokens. Dynamic aliases, `send`, reopenings, and refinements must diagnose, never silently skip. Differential CRuby runs plus malformed-macro diagnostics should cover all accepted and refused forms.

**Impact / effort.** Opens idiomatic Rails/DSL declarations without runtime dispatch overhead; avoids bloating the emitter. Confidence: high for literal declarations, medium for macro evaluation. Effort: medium for literal `include`/`class_eval`/`method_missing`; high for general macros.

**Open questions.** Should provenance survive into emitted Blood diagnostics? Which Rails fixtures in `host/rails/` justify prioritizing module concerns versus macro helper evaluation?

**Sources.**
- [Keep & Chauhan, Concrete Partial Evaluation in Ruby](https://andykeep.com/pubs/escience-08.pdf) — safety requires known receiver/args and no shared-state mutation; most core methods unsafe.
- [Seaton, AST Specialisation and Partial Evaluation for Ruby](https://chrisseaton.com/truffleruby/meta16/meta16-ruby.pdf) — dynamic metaprogramming relies on caches and runtime specialization.
- [Ren & Foster, Just-in-Time Static Type Checking for Dynamic Languages](https://arxiv.org/abs/1604.03641) — Hummingbird gathers method signatures as metaprogramming creates them.
- [Refactorings for replacing dynamic instructions with static ones: Ruby](https://doi.org/10.1145/3264637.3264645) — dynamic method/class construction as a refactoring target.

---

## 08 — Closed object-union narrowing instead of whole-program `Cell` fallback

**Mechanism.** Represent a slot's object type as `Object(c)` or a closed union of ≤N class tags, with `Cell` as the top. Join argument/return/field flows into unions; narrow locally on `is_a?` / `case when Class` arms and via `nil?`/truthiness. Inside a narrowed arm, emit monomorphic layout and direct calls for that class instead of runtime tag matches.

**Why hgb / novelty.** Any `is_a?(UserClass)` or `case ... when Class` sets `p.visitor` in `src/syntax/parser.blood:578` and `parser_expression.blood:406`, and `program_types` in `src/check/visitor.blood:6-41` skips `infer` entirely, assigns `Type.Cell` to every node and emits a separate `Heap`/frame backend. Every `Send`, `Binary`, `Index`, and `Length` in `visitor.blood:234-320` performs dynamic tag dispatch (`match t$a { .Object$c ... }`, `cell_add`, `cell_length`). `poly.blood` only tags `Text|Int|Array` (`Type.Poly`) for primitives; `Type` (`infer.blood`) has no object-union constructor, so object polymorphism is all-or-nothing. Existing passes (`array_pool`, `arena`, `recursion`) receive `Cell`/`Poly` and conservatively escape; `recursion` degrades to …

**Implementation sketch.**
- Extend `Type` with `ObjectsUnion(mask)` or a small bitset, ordered `Object(c) < Union < Cell`, and make inference over visitor programs compute per-node/per-slot sets rather than filling `Cell`.
- Refine on existing parser-emitted `.Narrow(slot, .Object(c))` nodes and `case` branches (`parser_expression.blood:440-483`); in true arm replace `c` in the set, in false arm remove it. Reuse the same walk for `MaybeObject` truthiness and `nil?`.
- Emit specialized arm bodies: static field offsets, direct `method$f` calls, concrete arithmetic/nullable handles, while keeping a single tag switch at union boundaries. Keep `Cell` for any value that joins to the top or escapes to unsupported ops.
- Extend `recursion`/`arena` facts to per-tag call signatures so recursive visitors avoid `Cell` cache and frame retention where narrowed.
- Preserve a clean fallback: if the analysis cannot bound a union or hits unsupported syntax, use the existing `visitor_code` path unchanged.

**Prior art / evidence.**
- Sorbet's flow-sensitive `is_a?`/`case` narrowing over `T.any` unions proves arm-local exact class types; TypeProf models this with `IsAFilter`/`Narrowing` vertices; TypeScript uses flow nodes. [inference: hgb can adopt the same lattice locally]
- SCCP with call-site sensitivity (Bernstein, 2025) shows interprocedural type sets must stay finite-height and callsite-sensitive to avoid collapsing to `Any`.
- RBS 4.0 inline annotations and Sorbet's RBS comments show demand for explicit signatures, but gradual `T.untyped`/casts are unsound for optimization without checks; hgb's closed world makes inferred sets safer.
- YJIT/ZJIT specialize on observed receiver class with guards, confirming monomorphic arm specialization pays off in Ruby workloads.

**Risks and verification.**
- Union explosion on recursive trees; bound member count and widen to `Cell` deterministically.
- Narrowing must respect aliasing through fields/arrays and loop joins (paths that carry pre-guard objects); restrict to local/immutable reads initially.
- Differential-test each narrowed program against CRuby and compare `--passes none` vs enabled; add unit tests on `visitor.blood` type joins and fallback cases.

**Impact / effort.** High payoff on class-pattern visitors (removes per-op tag matching and frames); medium-high confidence; medium-high effort (type constructor + emitter specialization + tests).

**Open questions.**
- Can union narrowing share one code path with `Type.Poly` instead of maintaining two tagged systems?
- Which subsets of `visitor.blood` programs (e.g., immutable recursive trees) should bypass `Cell` first?

**Sources.**
- [Sorbet union types](https://sorbet.org/docs/union-types) — `T.any` plus `is_a?` narrowing is the reference semantics.
- [Sorbet flow-sensitive typing](https://sorbet.org/docs/flow-sensitive) — exact list of narrowing constructs and local-only limits.
- [Interprocedural sparse conditional type propagation](https://bernsteinbear.com/blog/sctp) — finite lattice, interprocedural joins, call-site sensitivity; annotations/gradual types are not sufficient for optimization.
- [TypeProf narrowing](https://github.com/ruby/typeprof/blob/v0.31.1/lib/typeprof/core/env/narrowing.rb) — Ruby implementation of filter-based branch narrowing.
- [RBS 4.0 changelog](https://github.com/ruby/rbs/blob/master/CHANGELOG.md) — inline RBS syntax context for optional explicit hints.
- [YJIT paper](https://doi.org/10.1145/3486606.3486781) — guarded monomorphic specialization in Ruby.

---

## 09 — Range-proved numeric guards and div/mod strength reduction

**Mechanism.** Add a signed-interval plus nonzero/congruence fact pass that propagates through branches and loops (widening at backedges) and feeds the emitter. Where a fact proves an i64 operation cannot overflow or trap, emit wrapping arithmetic instead of checked operations; where it proves a divisor nonzero and not `MIN / -1`, emit unchecked floor division/remainder and fuse `a / b` and `a % b` into one quotient. For loop-invariant runtime divisors, hoist a reciprocal once and use multiply-high; for linear induction variables, reduce `base + i*k` to a stepping pointer only inside the proven range.

**Why hgb / novelty.** hgb’s native path is already unboxed (`i64`/`f64` in `src/emit/compiler_expr.blood:88-89`), so NaN boxing/fixnum/flonum tagging (mruby, CRuby) and `BigDecimal`/`Rational` fast paths would add runtime semantics before any native win; the interpreter (`src/runtime/runtime.blood:6`) lacks `.Float` entirely. Existing numeric proofs are local: `src/emit/compiler_analysis.blood:269-341` bounds quotients/magnitudes only inside guarded output regions, `src/passes/wide.blood` promotes growing slots to BigInt, and `range_sum`/`affine`/`modular_fold` pattern-match specific loops. Nothing provides general loop-carried intervals, div/mod fusion, or linear-index strength reduction in non-output code.

**Implementation sketch.**
- New `src/passes/numeric_range.blood` producing per-node `[lo, hi]`, nonzero, and sign facts; widen loop-carried slots to the loop bound or drop the fact; intersect on branch guards and `while` tests; exclude `wide_slot`/`wide_value`.
- In `src/emit/compiler_calls.blood:370+` and `compiler_analysis.blood`, consume facts to select wrapping ops, `div_rem`, and magic-number division; extend `emit_floor_division` beyond positive literals to negative/invariant divisors.
- Add an induction-variable rewrite for unit-step loops with linear address expressions, guarded by the same interval proof and falling back to the checked expression.
- Expose through `src/passes/optimize.blood` pass controls and `--inspect --optimizations`; keep original paths on any failed proof.
- Do not touch floats (NaN/ordering) or BigInt paths.

**Prior art / evidence.**
- LLVM’s InductiveRangeCheckElimination and SimplifyIndVar remove range checks/`with.overflow` using SCEV ranges ([IRCE](https://github.com/llvm/llvm-project/blob/master/llvm/lib/Transforms/Scalar/InductiveRangeCheckElimination.cpp), [D18685](https://reviews.llvm.org/D18685)).
- Constant division becomes multiply-high/magic numbers; Go’s `divmod` rules share quotient/remainder ([Lemire](https://lemire.me/blog/2021/04/28/ideal-divisors-when-a-division-compiles-down-to-just-a-multiplication), [Go rules](https://github.com/golang/go/blob/master/src/cmd/compile/internal/ssa/_gen/divmod.rules)).
- Flonum/NaN-boxing literature targets dynamic tagged values, not statically typed native code ([mruby boxing](https://github.com/mruby/mruby/blob/master/doc/internal/boxing.md), [Koichi flonum](https://atdot.net/~ko1/activities/2014_rubykaigi_pub.pdf)).
- `[inference]` hgb’s checked Blood calls likely survive backend optimization because overflow is an observable trap, so explicit proof should pay off in hot integer loops.

**Risks and verification.**
- Interval arithmetic must itself use checked bounds; loops with mutated bounds, aliases, calls, or exits must invalidate facts, and traps for zero/`MIN / -1` and overflow must remain exact.
- Add CRuby differential tests plus focused proof/refusal tests; compare enabled vs disabled and check `--diff` on representative programs.
- Verify no interaction with `wide`, array-index bounds, or float comparisons.

**Impact / effort.** Payoff: removes checked-add/mul and idiv/irem from proven hot loops—`[inference]` medium-high, bigger on integer benchmarks than div-only. Confidence: medium. Effort: medium-high (one dataflow pass plus emitter paths and tests).

**Open questions.**
- How much do Blood/LLVM already elide from checked operations, and what remains in final assembly?
- Should facts be intraprocedural only or summarized per helper/loop for cross-function call sites?

**Sources:** [LLVM SCEV range analysis](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Analysis/ScalarEvolution.cpp), [LLVM SimplifyIndVar](https://llvm.org/docs/doxygen/SimplifyIndVar_8cpp_source.html), [Jasper strength reduction](https://jasper-aa64.github.io/posts/strength-reduction-arithmetic), [mruby boxing notes](https://github.com/mruby/mruby/blob/master/doc/internal/boxing.md).

Skipped runtime/interpreter boxing and BigDecimal/Rational work because the native subset is already unboxed and those types are unsupported; main risk is an unsound interval widening silently skipping an observable overflow trap.

---

## 10 — Frozen literal folding and canonicalization

**Mechanism.** Fold pure `Text` `+` / template trees at compile time, intern identical literals into one per-program constant, and attach byte length, ASCII bit, and char count.
**Why hgb / novelty.** `fold.blood:7-11` folds only integer arithmetic; `compiler_expr.blood:251` emits each literal inline and `text_fast.blood:114-121` recognizes ASCII only for one char-append. Every `Text` read clones (`compiler_expr.blood:303`), so repeated literal loops allocate per iteration.
**Implementation sketch.**
- Pass after `fold`: evaluate literal-only `+`, templates, and tiny literal `*` (cap ~4 KiB); preserve exact escaping/NUL bytes.
- Emit each unique literal once in a static pool; feed `literal_text_size`/`text_sizes` with stored metadata instead of pattern checks.
- Borrow pool literals for comparison/index/hash consumers.
**Prior art / evidence.**
- MSVC `/GF` and GCC/LLVM merge duplicate literals, reducing image size (observed).
- Ruby freezes/interns literals and precomputes embedded hashes (`#20415`, byroot).
- [inference] Blood may share rodata, but per-execution `str` copies inside loops remain.
**Risks and verification.** Verify byte-identical behavior for escapes, NULs, invalid UTF-8, and large literals; guard any object-identity semantics. Use `--inspect` decisions and CRuby differentials.
**Impact / effort.** Medium size/loop-allocation win; high confidence; small-medium.
**Open questions.** Does Blood expose static string constants/identity? Which hot literals justify precomputed hashes?

**Sources.**
- [MSVC /GF](https://learn.microsoft.com/en-us/cpp/build/reference/gf-eliminate-duplicate-strings?view=msvc-170) — single copy of identical image strings.
- [byroot frozen literals](https://byroot.github.io/ruby/performance/2025/10/28/string-literals.html) — immutability enables interning.
- [Ruby #20415](https://bugs.ruby-lang.org/issues/20415) — embedded literal hashes precomputed at compile time.
- [Lemire dedup](https://lemire.me/blog/2022/09/23/optimizing-compilers-deduplicate-strings-and-arrays/) — compiler constant deduplication.

### 10.1 — Span-backed Text and flattened `+` chains

**Mechanism.** Keep unassigned locals derived from immutable `Text` (`slice`, `strip`, `chomp`, `delete_prefix`) as `view str` spans over the owner; lower left-deep `Text + Text` chains into one allocation.
**Why hgb / novelty.** `text_slice`, `strip`, and edge methods clone (`buffers.blood:240-260`, `core.blood`); `Text+Text` calls `std.text.concat` per pair (`compiler_calls.blood:293`). Only immediate split fields use `SplitSpan` (`collections.blood:82-112`, `compiler.blood:303-333`) and `split_line` (`text_fast.blood:163-177`), so stored substrings still copy.
**Implementation sketch.**
- Generalize the `split_fields`/`emit_local_split` proof to slices: immutable base, read-only non-escaping consumers, fallback to clone.
- For `+` chains, reuse `append_chain` shape with a `Text` root; evaluate operands once, sum lengths with caps, append into one result.
- Keep `Buffer` mutable backing unchanged; rope only for loop-carried builders if measurements justify it.
**Prior art / evidence.**
- Specializing Ropes for Ruby reports `SubstringRope` wins with eager thresholds (observed paper).
- Boost ropes share substring pieces and concatenate cheaply (docs).
- [inference] hgb's mostly single-shot pipelines likely favor flattening over a full rope tree.
**Risks and verification.** Preserve Ruby evaluation order, base rebinding/aliasing, `Thread.pass`, and memory retention by spans; test strip/slice edges and frozen inputs against CRuby.
**Impact / effort.** High for CSV/record slicing; medium confidence; medium effort.
**Open questions.** Does Blood's `view str from` checker allow loop-scoped spans? Minimum chain length where flattening beats `std.text.concat`?

**Sources.**
- [Specializing Ropes for Ruby](https://eregon.me/blog/assets/research/specializing-ropes-for-ruby.pdf) — lazy substrings need eager cutoffs.
- [Boost rope overview](https://stl.boost.org/ropeimpl.html) — shared pieces across ropes.
- [Ruby #20222](https://bugs.ruby-lang.org/issues/20222) — literal dedup semantics.

### 10.2 — Memoized ASCII/encoding facts

**Mechanism.** Cache an ASCII tri-state on `Buffer` (invalidated by `setbyte`/append) and propagate static ASCII proofs for immutable `Text`; skip repeated `is_ascii` scans.
**Why hgb / novelty.** `Buffer` stores only `binary` (`buffers.blood:11-15`); `utf8_length` (`198-201`), `string_advance`/`string_back` (`219-233`), and `ascii_only?` (`core.blood:76`) rescan bytes. `text_sizes` memoizes lengths only for literal/parameter cases (`text_fast.blood:114-146`).
**Implementation sketch.**
- Add a tri-state ASCII field to `Buffer`; poison it on `setbyte` and non-ASCII appends; compute opportunistically during existing scans/appends.
- Derive node-level Ascii/Unknown from literals, integer `to_s`, char/byte reads; optionally memoize parameter checks lazily like `text_sizes`.
- Specialize advance/back with static ASCII; retain `utf8_step` fallback for unknown/malformed input.
**Prior art / evidence.**
- simdutf's "less than one instruction per byte" validator makes ASCII fast paths first-class (paper).
- Rust and GNOME reports show large ASCII scan speedups (sources).
- Ruby keeps `single_byte_optimizable` and encoding fast paths in `string.c` (observed).
- [inference] hgb's valid-UTF-8 `Text` domain makes per-buffer byte caching cheaper than full Ruby encoding tables.
**Risks and verification.** Invalidate after `setbyte` (implicit binary), preserve malformed UTF-8 behavior, cover borrowed spans; differential tests mixing `b`, byteslice, and ASCII/non-ASCII.
**Impact / effort.** High for length/slice-heavy input; medium confidence; small-medium effort.
**Open questions.** Is a tri-state needed beyond `Buffer`? Can ASCII be computed during reserve/append at zero extra pass?

**Sources.**
- [Validating UTF-8 In Less Than One Instruction Per Byte](https://arxiv.org/html/2010.03090v5) — ASCII blocks dominate validation.
- [GNOME UTF-8 validation performance](https://blogs.gnome.org/chergert/2024/10/01/utf-8-validation-performance) — large ASCII speedups.
- [c-utf8](https://github.com/chansen/c-utf8) — 16-byte ASCII fast path.
- [Ruby string.c](https://github.com/ruby/ruby/blob/master/string.c) — `single_byte_optimizable` specialization.

Not checked: no benchmarks or code edits; benefit estimates are inferred from current emission patterns and cited prior art. Risk: Blood's ownership/lifetime rules may restrict span lifetimes.

---

## 11 — Ordered constant-key hash shapes

**Mechanism.** A hash whose complete key universe is known at compile time becomes an ordered shape: typed value slots, a presence bitmask, and a compact key-ID order list. Inserting a known key appends its ID unless present; overwriting a value keeps its position; deleting removes its ID; reinserting appends, matching Ruby order. Reads and writes address slots by key ID without string hashing, while iteration walks the order list.

**Why hgb / novelty.** Packed/typed arrays are already handled by inferred pools (`RArray` dense integers plus spill, separate `floats`, `strings`, and `objects.refs` in `src/passes/sparse.blood`, `src/emit/collections.blood`), so V8-style elements-kind lattices would duplicate existing specialization. Class layout is also static (`Instance$c` fields in `src/emit/compiler.blood:255-280`, `src/emit/value_objects.blood`). The gap is mutable, ordered hashes: `stable_shapes` (`src/emit/hash.blood:16-76`) only covers non-escaping immutable literal hashes with unique keys and rejects insertion, deletion, and iteration. Existing hash containers (`src/emit/collections.blood:150-349`) preserve order through `Map` views and `shift_remove`, but still hash strings on ac…

**Implementation sketch.**
- Add an analysis after type inference building bounded shape chains per local or field hash from literal-key writes, deletes, and branch joins; widen to generic maps on dynamic keys or unknown aliases.
- Emit typed slot arrays (`i64`, `str`, or `HashEntry` by existing `Dict`/`TextDict`/`MixedDict` tag), a presence mask, order IDs, and a static key table for `keys`/`each`.
- Reuse `stable_shapes` guards and `src/emit/compiler_statements.blood:515-568` codegen; defer interprocedural caller-shape sets.
- Preserve fallback promotion by replaying order; keep `src/runtime/` and `visitor_runtime.blood` generic containers unchanged.

**Prior art / evidence.**
- V8 Maps use compile-time transition chains to turn property names into fixed slots; deoptimization guards mutable fields. [Observed]
- CRuby Object Shapes similarly optimize instance-variable access. [Observed]
- Storage strategies report ~18% speedups from specialized collection representations in PyPy; Ruby's `st_table` uses dense entry arrays plus hash bins for insertion order. [Sourced]
- `[inference]` Hash shape chains should cut hashing and pointer chasing while preserving order; no hgb prototype exists.

**Risks and verification.**
- Must preserve deletion/reinsertion order, overwrite positions, `keys`/`each`, defaults, aliases, and the runtime error on structural mutation during iteration; reject unprovable shapes.
- Differential-test against CRuby, add analysis refusal tests, expose decisions via `--inspect --optimizations`, and compare disabled/enabled builds.
- Bound shape growth from loops and branches; fall back cleanly.

**Impact / effort.** High for map-heavy literal-key code; medium confidence; medium effort.

**Open questions.**
- How many hgb workloads keep hash key sets closed while still iterating them?
- Is interprocedural shape specialization worth it, or should it remain local?

**Sources.**
- https://v8.dev/docs/hidden-classes — transition chains turn property names into slots; const fields require guards.
- https://arxiv.org/abs/1507.02437 — typed object shapes and propagation removed 48% of type tests and cut runtime 25% in Higgs.
- https://github.com/ruby/ruby/pull/6386 — CRuby Object Shapes model instance-variable layouts, without hash insertion order.
- https://github.com/ruby/ruby/blob/master/st.c — Ruby's ordered table combines entry arrays with open-addressed hash bins.
- https://hpi.uni-potsdam.de/hirschfeld/publications/media/BolzDiekmannTratt_2013_StorageStrategiesForCollectionsInDynamicallyTypedLanguages_AcmDL.pdf — per-container storage strategies save memory and yield ~18% gains.

Skipped: no prototype or benchmark was run; shape-count limits and payoff are inferred. Risk: finite-shape analysis may reject many real Ruby hashes and must never alter observable order.

---

## 12 — Table-driven non-local exits and unwind-free hot regions
**Mechanism.** Move handler discovery out of the normal path: a function carries a static catch table keyed by PC/statement range, consulted only when a `raise`, `throw`, block `return`, or failure actually occurs. Blocks and their `break`/`next`/`return` already inline in hgb; give each inlined block a compile-time catch entry and route non-local exits to one shared cleanup/return epilogue instead of duplicating cleanup or carrying landing-pad checks per iteration. In hot regions, prove no operation can fail or raise and emit a specialization that drops `?`, `fails`, and cleanup guards entirely.

**Why hgb / novelty.** hgb’s AOT subset has no `rescue`/`ensure`; `Raise` lowers to `fail RubyException {}` (`src/emit/compiler_statements.blood:220-223`) and `e.raises` is a single program-wide flag (`src/emit/compiler.blood:459-471`) that puts `RubyException` in every I/O function’s `fails` list (`src/emit/compiler_functions.blood:115-119`). Every I/O call carries `?`, and `defer` cleanup is emitted per object binding (`compiler_statements.blood:140`) and per output-file bind (`:76`). Blocks/yields are statically inlined (`src/syntax/parser_program.blood:635-652`) with `break`/`next` becoming plain `break`/`continue`; `src/runtime/blocks.blood` only catches `MissingFeature` for `rescue LoadError`. Existing passes optimize arithmetic, memory, and output, bu…

**Implementation sketch.**
- `src/check`: compute transitive per-function `may_raise`/`may_fail` over the call graph and inlined blocks; checked arithmetic traps stay terminating, not unwinding. Expose a new `fault` pass option and `--inspect` report in `src/passes/optimize.blood`.
- `src/emit`: emit a no-failure clone/region when a hot loop’s reachable operations cannot fail (after inlining, guard evaluation, and builtin lowering), removing `?` and the `RubyException` edge; keep the current fallback otherwise.
- Demote `defer` to explicit end-of-scope/loop-tail cleanup when no `?`, `fail`, `return`, or `break` can intervene; retain `defer` otherwise.
- Give inlined block exits and future `throw`/`catch` literal tags a compact sorted catch table (range → target), binary-searched only on the throw path; dynamic tags fall back to a runtime catch-frame map.
- `src/runtime/blocks.blood`: replace flag-based `scope.returned` propagation with the same table/status model so interpreter and AOT share semantics.

**Prior art / evidence.**
- LLVM uses `invoke`/`landingpad` and static tables: normal-path code contains no handler setup or registration ([LLVM EH](https://www.llvm.org/docs/ExceptionHandling.html)).
- CPython 3.11 replaced `SETUP_FINALLY`/`POP_BLOCK` with `co_exceptiontable`, a compact varint binary-search table inspected only on raise; handler lookup still includes stack depth and `lasti` ([CPython](https://github.com/python/cpython/blob/main/InternalDocs/exception_handling.md)).
- `setjmp`-style handlers save context on entry and constrain register allocation; table-driven unwinding moves cost to the throw path [inference from LLVM/CPython designs].
- Ruby’s `throw`/`catch` is cheaper than `raise`/`rescue` in microbenchmarks because it skips exception-object construction and backtrace work, not because unwinding is free ([benchmark](https://gist.github.com/maxim/58105aa34f18b64cd2583fe1c857c060)).

**Risks and verification.**
- Cleanup order must match Ruby exactly for `ensure`/block return; conservatively keep `defer` when any exit can occur between binding and scope end.
- Pool/arena rewinds (`compiler_statements.blood:136-140`) must still run on abnormal exits; test break/next/return from inlined blocks across nested loops and `OutputFile`.
- Differential-test against CRuby using `test/language/blocks.rb`, plus pass on/off timings per `docs/plans/compiler-optimizations.md`; verify `--inspect` decisions.

**Impact / effort.** Payoff: [inference] removes branch/error-edge overhead from hot loops and shrinks fails/cleanup code; confidence medium; effort medium (new check analysis + emit option + tests).

**Open questions.** Should `throw`/`catch` be added as a first-class AST extension next, sharing the same catch-table representation? How much does Blood’s own `fails` lowering already use unwind tables, which would change the expected AOT win?

**Sources.**
- [LLVM Exception Handling](https://www.llvm.org/docs/ExceptionHandling.html) — table-driven unwinding keeps handlers out of normal flow.
- [CPython exception handling internals](https://github.com/python/cpython/blob/main/InternalDocs/exception_handling.md) — compact binary-search exception table, consulted only on raise.
- [Ruby control expressions](https://docs.ruby-lang.org/en/master/syntax/control_expressions_rdoc.html) — `throw`/`catch` and `break`/`next`/`return` semantics.
- [Ruby catch/throw vs raise benchmark](https://gist.github.com/maxim/58105aa34f18b64cd2583fe1c857c060) — `throw` is cheaper than `raise` but still non-zero.

---

## 13 — Interprocedural Partial Escape Analysis for Stack Objects

**Mechanism.** Compute a closed-world, per-parameter escape summary per method (does param flow to return, a field store, a global/array, or an unknown call?). Then materialize a fresh object in scalar registers only along paths where its summary says it escapes, and keep it as fields-on-stack otherwise. This extends the existing all-or-nothing local proof to calls and branches.

**Why hgb / novelty.** `src/emit/value_objects.blood:74-180` (`StackObjects`, `field_method`, `stack_layout`) already scalar-replaces fresh objects, but only when every use is a field expression with *no calls*, and `ObjectUses.expressions` treats any non-`field_method` `Send`/`Call` argument as escape. `src/passes/arena.blood:198-270` rewinds an entire loop iteration and vetoes whole pools (`scan`, `PoolGraph`), never sinking allocation past a conditional. hgb is whole-program with one concrete signature per method and statically resolved `Send`/`Call`, so parameter summaries are cheap and exact — unlike dynamic-language JITs that must speculate.

**Implementation sketch.**
- New `src/passes/escape.blood` (or extend `value_objects`): fixed-point over `p.functions` producing, per param, bitset `{returned, stored_field, stored_array, unknown_call, passed_to_known}`; recursive cycles converge pessimistically (mirror `array_pool.blood`'s `fresh_function` effect fixpoint).
- Allow `ObjectUses.expressions` to mark a fresh object *candidate* when passed only to params whose summary is `none` (plus existing `field_method`), and to record `borrows` for the callee's receiver/args recursively.
- Partial materialization: when a fresh object escapes on only one branch of `.Branch`/`.If`, emit field scalars in both branches and construct a pooled object only on the escaping edge (Stadler-style lazy virtual object).
- Emissions: reuse `StackObjects` representation in `src/emit/compiler.blood:493`; `compiler_statements.blood:139` (arena temporaries) stays the fallback for dynamically-receiving objects.
- Viewer/`--inspect --optimizations`: one line per rejected/sunk site, as `arena` already does (`arena.blood:253`).

**Prior art / evidence.**
- Stadler et al., *Partial Escape Analysis and Scalar Replacement for Java* (CGO 2014): path-sensitive escape lets allocations sink past branches; substantial allocation reduction. https://dl.acm.org/doi/pdf/10.1145/2581122.2544157
- Kotzmann–Mössenböck (HotSpot C1) and Gay–Steensgaard connection-graph EA provide interprocedural summaries for stack allocation. https://ssw.jku.at/Research/Papers/Ko05/
- PyPy `toy optimizer` allocation removal and LuaJIT `lj_opt_sink.c` show value/escape-based sinking with no global escape analysis; LuaJIT notes dynamic escape points make whole-program EA hard. https://pypy.org/posts/2022/10/toy-optimizer-allocation-removal.html
- `[inference]` hgb's closed-world static dispatch removes LuaJIT/PyPy's escape-point uncertainty, so summary precision should exceed JIT approaches.

**Risks and verification.**
- Audio/recursion/unknown builtins must force `unknown_call` escape; guard on all `Builtin`/`Binary`/`Template` receiver paths as `value_objects.blood:46-66` does.
- Ruby mutation through aliases/fields: keep field-store escapes conservative unless the owner is provably unique, as `StackObjects` already does.
- Differential CRuby tests for escaping-through-helper, recursive helper, and one-branch escape; `--inspect` refusal reasons for each.

**Impact / effort.** High payoff on helper-call-heavy object code (currently all such objects heap-allocate); medium-high confidence; ~medium effort (summary fixpoint + branch-sinking emitter).

**Open questions.**
- Should summaries be per-class field graph or per-object-instance path–sensitive (cost vs. precision)?
- Can the same summary feed `arena` loop pool filtering in `arena.blood:198` to free blocked pools?

**Sources.**
- https://dl.acm.org/doi/pdf/10.1145/2581122.2544157 — partial escape analysis and scalar replacement path sensitivity.
- https://ssw.jku.at/Research/Papers/Ko05/ — C1 escape analysis with interprocedural helper summaries.
- https://kipply.github.io/blog/escape-analysis/ — survey of escape analysis across PyPy/LuaJIT/V8/Go.
- https://pypy.org/posts/2022/10/toy-optimizer-allocation-removal.html — allocation removal based on value escape.

Skipped implementing/profiling anything; the stack-object representation and CLI flags were inferred from `value_objects.blood` and `compiler.blood` without building or running the compiler.

---

## 14 — Region summaries with copy-out promotion and free-list reclamation

**Mechanism.** Infer a per-function region effect summary—parameters are borrowed (read-only), retained (stored in fields/arrays/globals/returned), or mutated; allocations are fresh and owned; results escape to caller—then assign allocations to a lexical/call region stack. Reclaim a region at its checkpoint, promoting only escaped subgraphs into the caller's region via copy-out with handle remapping. Replace suffix-only `truncate` with per-pool free lists so older live handles no longer pin every later allocation.

**Why hgb / novelty.** `src/passes/arena.blood` is syntactic and intraprocedural: loop rewinds block on calls, carried refs, field writes, and older retained handles; it reclaims only suffixes of `objects.pool$c`, `objects.refs`, and `buffers` (`arena.blood:85-104`, `:185-283`). `src/passes/regions.blood` only shortens local array lifetimes; `liveness.blood` tracks scalar dead floats, not heap handles. `value_objects.blood:274-320` stack-promotes single-owner objects with field-only borrows. No pass computes cross-method borrow/retain summaries—`VisitorFrames` only propagates an `allocates` bit (`src/check/visitor.blood:132-160`). Ruby source cannot carry ownership annotations, so inferred summaries plus conservative fallback are the novel part.

**Implementation sketch.**
- Compute a call-graph fixed point in `src/check/` or a new pass after type inference: per parameter classify `borrow`, `retain`, `mutate`; per return classify `owned-fresh`, `borrowed-param`, `existing`; record field/array writes and unknown builtins as escaping.
- Assign region IDs to allocations and checkpoints (loop iteration, function call/return); emit a region stack reusing `e.arena` and `compiler_statements.blood:137-141` cleanup style, but with per-pool free lists and a suffix fast path.
- At calls, pass borrowed handles unchanged; allocate fresh returns in the caller region. On an escape into an older container, either keep the object in the older region or copy-out the escaped subgraph, remap destination handles, then reclaim the child region.
- Add debug-only generation checks (parallel `Vec<u32>` or poison value) to trap stale-handle reads; expose reasons via `--inspect --optimizations` and an independent pass control.
- Extend `local`/borrow logic to reuse summary-proven borrows for helper calls, removing unnecessary snapshots.

**Prior art / evidence.**
- Tofte–Talpin region inference places values in a region stack and frees regions at exit using constraint-based lifetime inference. [source]
- MLKit's TOPLAS algorithm shows region inference is practical in a real compiler, but relies on typed, mostly functional values. [source]
- Cyclone proves safe region reclamation with explicit annotations; hgb must infer them. [source]
- GoFree (CGO 2025) inserts frees from escape analysis in a GC language, showing short-lived-object deallocation can coexist with managed runtime fallback. [source]
- `[inference]` Copy-out promotion is novel for hgb; existing hgb code only truncates suffixes and never moves/remaps handles.

**Risks and verification.**
- Ruby aliasing: copying an escaped object breaks identity/mutation if another alias survives. Restrict promotion to a single-owner fresh subgraph; otherwise fall back to retaining the whole region.
- Exceptions, `break`/`next`, `Thread.pass`, and worker heaps must unwind region checkpoints correctly; skip `p.threaded` paths until proven.
- Differential CRuby tests plus debug generation checks and allocation counters, following `docs/plans/compiler-optimizations.md` acceptance criteria.

**Impact / effort.** Payoff: unlock helper-heavy loops and non-LIFO reclamation; likely lower peak bytes and ref-pool growth. Confidence: medium for summaries/free lists, lower for copy-out. Effort: medium-high (summary analysis, emitter, runtime free lists, debug tags).

**Open questions.**
- Can promotion be restricted to non-aliased fresh graphs without missing common Ruby patterns?
- Do raw `u64` handles in `objects.refs` require a generation table, or can debug-only checks suffice?

**Sources.**
- [A Region Inference Algorithm (TOPLAS 1998)](https://elsman.com/mlkit/pdf/toplas98.pdf) — constraint-based region inference used in MLKit.
- [Region-Based Memory Management (Information and Computation)](https://dlnext.acm.org/doi/10.1006/inco.1996.2613) — region stack semantics and deallocation at region exit.
- [Region-Based Memory Management in Cyclone](https://www.cs.cornell.edu/projects/cyclone/papers/cyclone-regions.pdf) — type-safe regions with explicit programmer annotations.
- [GoFree: Reducing Garbage Collection via Compiler-Inserted Freeing (CGO 2025)](https://homes.cs.washington.edu/~mernst/pubs/explicit-free-cgo2025.pdf) — escape analysis driving safe early deallocation in a managed language.
- [Reference Capabilities for Flexible Memory Management](https://dl.acm.org/doi/10.1145/3622846) — ownership/capability discipline for memory safety; informs inferred retain/borrow summaries.

Skipped: builds, benchmarks, and CRuby differential runs (read-only investigation); copy-out promotion's real payoff and handle-identity safety remain unverified.

---

## 15 — Deferred RC across region boundaries, restricted to acyclic class SCCs

**Mechanism.** hgb already has a stack-discipline memory model: `objects.pool$c`, `buffers`, `objects.refs`, `collections.parts` are append-only typed `Vec`s truncated at static *marks* (`arena.blood:emit_arena`, `buffers.blood:release_buffers`, `compiler_statements.blood` activation `defer` that only truncates if the handle is last). Collection is all-or-nothing per mark (`!objects.retained`). Instead of a tracing GC, attach a small count per pool slot *only across the mark boundary*: stores into heap storage (object fields, `objects.refs` elements, part/array writes) increment the target's count; truncating a region walks the freed suffix (or records a sparse dirt/remembered list) and decrements, cascading to zero. Stack-local handles stay uncounted — prec…

**Why hgb / novelty.** `arena.blood:pool_graph` already computes a closed-world class reference graph (`fields`, `writes`, `roots` via `object_class`), and `value_objects.blood:ObjectUses`/`stack_objects` already proves unique owners and field-only borrows. No existing pass reclaims anything *outside* a statically selected loop/activation; `arena` explicitly bails on carried references, mutable reference fields (`SetField` on reference types, `arena.blood:collect_batches`), and `Objects`/`Parts`. Deferred RC composes with `arena`: regions remain the fast path, and only the escaped residue becomes countable.

**Implementation sketch.**
- New pass after `arena`: SCC the `pool_graph.fields` + `writes` edges; mark classes in nontrivial cycles or self-edges.
- Emit per-pool `Vec<u32>` counts + free list only when a class is acyclic; cyclic classes keep today's whole-mark truncation (or trial deletion later).
- Instrument the store sites hgb already lowers (`SetField` in `compiler_expr.blood`, `objects.refs` fill/Write in `compiler_expr.blood:144`, `compiler_calls.blood:403`): decrement old handle, increment new.
- At `emit_arena`/`release_buffers` rewind, release suffix handles and push freed indices to the free list; make `New`/buffer allocation pop from it.
- `--explain` prints per-class SCC verdict and countable pools; add an `--opts.no-rc` toggle for differential runs.

**Prior art / evidence.**
- Deferred RC removes stack-slot increment/decrement traffic; URC shows hybrid RC+tracing wins where demographics differ (Blackburn & McKinley, OOPSLA'03).
- ISMM'12 "Down for the Count?" reports tuned RC competitive with tracing but *requires* cycle support and careful coalescing — tail of that paper notes RC's real cost is the mutator write barrier [inference: hgb's static write-site enumeration cheapens this].
- Bacon & Rajan trial deletion collects cycles from candidate roots; only cyclic SCCs need it.
- Perceus shows unique-owner drop-without-decrement plus reuse, matching `stack_objects` uniqueness.

**Risks and verification.**
- Index handles cannot be swap-removed (aliases in locals/fields); a free list is mandatory, so instance headers are not reclaimed — only buffer bytes and ref/part payloads, which are the bulk.
- Region exit must continue to conservatively keep any suffix reachable from older arrays; verify by extending `optimize_tests` with a differential `--diff` harness against `no-rc`.
- Cycles through arrays (self-insertion) are possible even with acyclic class fields; block RC for pools reachable from `Objects`/`MaybeObjects` types initially.

**Impact / effort.** Payoff: bounded memory for long-running loops that `arena` rejects (carried refs, mutable fields) — the main gap today. Confidence: medium (correctness hinges on exhaustive write-site list). Effort: medium-high (one pass + emission hooks, no runtime change).

**Open questions.**
- Is mutation of reference fields common enough in the target Rails-like workloads to justify counts, or should this be limited to `Buffer` pools (string churn) as an MVP?
- Should counts be per-pool `u32` or piggyback on the existing `objects.retained` boolean as a coarse "1 owner" tag?

**Sources:**
- [Ulterior Reference Counting (Blackburn & McKinley, OOPSLA'03)](https://www.steveblackburn.org/pubs/papers/urc-oopsla-2003.pdf) — hybrid young-tracing/old-RC and deferred RC background.
- [Down for the Count? Getting Reference Counting Back in the Ring (ISMM'12)](https://www.steveblackburn.org/pubs/papers/rc-ismm-2012.pdf) — RC cost anatomy, cycle necessity, coalescing.
- [Concurrent Cycle Collection in Reference Counted Systems (Bacon & Rajan, ECOOP'01)](https://link.springer.com/chapter/10.1007/3-540-45337-7_12) — trial deletion for cyclic garbage.
- [Perceus: Garbage Free Reference Counting with Reuse (PLDI'21)](https://dl.acm.org/doi/epdf/10.1145/3453483.3454032) — unique-owner drop and allocation reuse.
- [Compiler Optimizations for Nondeferred RC (Joisha, ISMM'06)](https://dl.acm.org/doi/pdf/10.1145/1133956.1133976) — static elimination of redundant count ops.

Skipped: no web fetch of Swift/Nim implementation details (search quota hit); no verification runs (read-only role). Risk: the write-site enumeration is the whole correctness budget — any missing store path silently leaks or frees live handles, so gate behind a default-off flag until `--diff` proves it.

---

## 16 — Static heap sizing and reclaim-bookkeeping elision for one-shot programs

**Mechanism.** hgb has no tracing collector; emitted Blood keeps append-only `Vec` pools and reclaims them by truncating at loop exit (`src/passes/arena.blood:44-103`). That costs a per-iteration retention check plus repeated geometric growth. Use the existing fixed-trip-count recognizer (`capacity`, `src/passes/optimize.blood:94-123`) generalized to loops with a constant bound to multiply trip count by the per-iteration allocation count the `arena` scan already computes, then `Vec.with_capacity` each pool and byte buffer once at startup. In the same pass, if no value can be published into an older container anywhere in the program, omit `old_refs`/`retained`/guard emission entirely and reclaim whole phases at top level instead of per iteration (`src/emit/co…

**Why hgb / novelty.** `arena` reclaims but never sizes, and `capacity` is used only for one empty-array-literal pattern. Yet `docs/performance.md:149-166` shows template peak RSS of 30.1 MB vs Spinel's 5.2 MB and 23,342 reallocs in the threaded run — allocator capacity and growth traffic, not live data. No existing pass (`reserve`, `array_pool`, `arena`) predicts whole-pool high-water marks or removes retention bookkeeping for programs that never publish.

**Implementation sketch.** 
- Extend `arena.scan` to emit a per-pool per-iteration fresh-handle count and per-buffer byte upper bound from the `reserve` byte analysis (`src/emit/compiler_calls.blood:178`).
- Pair with affine loop bounds; sum branch arms conservatively; cap at the existing 8 MiB / 1,048,576 limits and reject symbolic/argv bounds.
- Emit one `Vec.with_capacity` for each bounded pool (objects, refs, parts, strings, arrays, buffer bytes) at `main` prelude (`src/emit/compiler.blood:590-615`).
- Whole-program mode: if `PoolGraph` proves no old-container publication and target is native one-shot (not `tools/web` cdylib), drop `retained` checks and `defer` truncations (`src/emit/compiler_statements.blood:140`); trap paths skip `defer` (`src/emit/output.blood:3`) so this relies on process exit.
- Expose decisions through `--inspect --optimizations` and pass controls.

**Prior art / evidence.** 
- Go's runtime arenas batch-allocate and bulk-free, and Go tooling (`gcpolicy`) disables scheduled collection for short-lived commands (`go.dev/src/runtime/arena.go`; `github.com/golang/go/issues/60651`).
- Go's GC guide quantifies GOGC's CPU-vs-memory tradeoff and explicitly notes escape analysis decides stack vs heap placement.
- Tofte–Talpin region inference and Cyclone eliminate runtime collection by static region assignment, including fixed stack regions where bounds are known [inference for mapping to hgb's pools].

**Risks and verification.** Over-reserving raises RSS; require constant bounds and compare peak RSS/alloc counts on the 10,000-page and 16,000-row scaled tests before/after. Guard `trip × per-iteration` overflow; reject loops with calls, raises, or early exits. Long-running WASM/cdylib modes must retain per-iteration reset.

**Impact / effort.** Medium-high for startup latency, RSS, and binary size on bounded batch programs; medium confidence; roughly one pass extension plus emitter and analysis tests.

**Open questions.** Can bounds be derived for argv-sized loops via the existing `--passed counts` benchmark pattern, or should it stay constant-only? Should whole-program elision key on native one-shot only?

**Sources.**
- [A Guide to the Go Garbage Collector](https://go.dev/doc/gc-guide) — GOGC memory/CPU tradeoff; escape analysis determines heap allocation.
- [Go runtime arena implementation](https://go.dev/src/runtime/arena.go) — manual bulk allocation/free before GC cycles.
- [golang/go#60651](https://github.com/golang/go/issues/60651) — proposal to compile without GC for short-lived programs.
- [Implementation of the typed call-by-value λ-calculus using a stack of regions](https://dl.acm.org/doi/10.1145/174675.177855) — static region inference replaces runtime reclamation.
- [Region-Based Memory Management in Cyclone](https://www.cs.cornell.edu/projects/cyclone/papers/cyclone-regions.pdf) — compile-time region effects enabling stack allocation.

*Skipped: running hgb benchmarks or inspecting Blood's own allocator; behavior assumed from emitted code and docs. Risk: RSS regressions if computed bounds are loose.*

---

## 17 — Stack-of-regions across calls: per-frame escape marks, recursion-safe reclamation, and shared-root worker arenas

**Mechanism.** Give every allocating function call a depth-indexed record of per-pool marks (one `usize` per object/buffer/reference pool) instead of the current single scalar mark/`retained` pair. At entry record marks; on every write/append, if the value was allocated in the current frame (`value_index >= frame.mark[pool]`) and the receiver is older (`receiver < frame.mark[class]`), latch `frame.escaped = true`. On return, pop the frame and truncate all pools to its marks only when `!escaped`, the returned handle is not in-frame, and no in-flight exception targets the frame. Because marks are per recursion activation, sibling/nested recursive frames reclaim independently while ancestor handles remain valid; stack discipline is preserved by the LIFO frame s…

**Why hgb / novelty.** `src/passes/arena.blood` only rewinds innermost scalar-test loops (`scan`), discarded buffer expressions (`discards_in`), and single-loop `batches_in`; it deliberately requires no overlapping marks and only main/thread roots. `src/check/visitor.blood` + `src/runtime/visitor_runtime.blood` show the interpreter already rewinds per-call hash frames via `leave_frames`, and OxCaml-style region typing shows per-frame marks work with recursion. Native calls/recursion and cross-call temporaries are unexplored. `src/emit/compiler_analysis.blood` `emit_thread_map` clones every heap pool per task (`local_objects`, etc.); `src/check/threads.blood` already proves shared data is read-only, so cloning is avoidable.

**Implementation sketch.**
- Static summary per function: bitmask of pools it may allocate in, plus whether it may store a young handle into an older container (two-side-effect summary propagated through call graph, similar to `visitor_frames`' fixed-point caller closure). Unmarked functions emit no frame code.
- Codegen: push `FrameMarks` at entry of marked functions, guard publication checks against `frame.mark`; compiled writers in `src/emit/compiler.blood:369-378` and `compiler_analysis.blood:77-88` already have the receiver/value handles needed.
- Threads: replace full `clone()` in `emit_thread_map` with a worker arena whose base contains only read-only roots (constants/singleton tables) and a bump region per task; move the returned scalar/text/fresh array out, then reset. `check_threads` already forbids writes to shared roots.
- Handle `raise`/`Exit` via a deferred/finally rewind or conservatively mark such functions non-reclaimable; recursion depth uses the frame stack, not code-site globals.

**Prior art / evidence.**
- OxCaml enforces function-body regions and nested regions at compile time; stack frames are reclaimed on return, with `exclave_` allowing local returns — supports per-frame reclamation semantics [1].
- Elsman & Henriksen (PLDI 2023) formalize parallel region inference with put-effects and region protection; races occur only when two threads allocate in one region [2].
- `visitor_runtime.blood` local `rewind_writes`/`retained_frames` is a working conservative publication summary for a dynamic language [repo-observed].
- Clone-per-worker cost in `emit_thread_map` is O(heap) per task; `[inference]` shared immutable roots plus per-task bump arena removes it.

**Risks and verification.** Aliasing through helper calls, globals, and array stores must be covered by a whole-program effect summary; unsummarized/unknown targets fall back to no rewind. Exception unwinding and early `return` need deterministic pop; verify with differential runs `--passes none/all` plus `BLOOD_THREADS` stress and targeted recursion/escape tests.

**Impact / effort.** Payoff: removes allocation cost/retains transient objects in recursive and helper-heavy code and per-task cloning. Confidence: medium-high for effects/summary, medium for exceptions. Effort: large (analysis + emission + worker runtime).

**Open questions.** Can summaries be computed over the typed `Program` before optimization without changing `choose_pass` reporting? Should worker return arrays move into caller pools or remain separately owned until join?

**Sources.**
- [OxCaml Stack Allocations Reference](https://oxcaml.org/documentation/stack-allocation/reference): function bodies and loops are regions; frames reset a separate stack pointer; `local`/escape typing.
- [Parallelism in a Region Inference Context (Elsman & Henriksen, PLDI 2023)](https://elsman.com/mlkit/pdf/parreg-pldi23.pdf): effect-based region protection for fork-join allocation; region stack discipline scales to parallelism.
- [ASAP: As Static As Possible memory management](https://www.cl.cam.ac.uk/techreports/UCAM-CL-TR-908.pdf): region-based management requires proving values do not escape their region.
- [MEA²: field-sensitive escape analysis for Go](https://dl.acm.org/doi/10.1145/3689759): generic function summaries make escape analysis interprocedural and field-sensitive.

Skipped runtime benchmarking and full exception-path analysis; risk is that unmodeled publication through dynamic helpers forces conservative fallback, limiting payoff.

---

## 18 — Immutable literal bank with proof-gated sharing and selective COW

**Mechanism.** Build one content-addressed literal bank before emission: canonical UTF-8 strings, integer-array vectors, and literal hash key/value pairs. Reuse bank entries directly when whole-program analysis proves a value is never mutated; otherwise materialize a fresh mutable object from the immutable template. Only promote a shared mutable constant to copy-on-write when object identity is proven unaliased; aliases of one object must keep seeing mutations together.

**Why hgb / novelty.** hgb already separates immutable `Text` from mutable `Buffer` (`src/check/infer_statements.blood`), giving a free frozen proof for strings, while `.Text` emission currently prints every literal independently (`src/emit/compiler_expr.blood`). `array_pool.blood` recycles dead iteration-local storage but never shares live equal values; `constants.blood` keeps mutable `Option` slots and clones each read; `p.array_constants` are deduplicated by source node, not content, and remain mutable (`src/emit/compiler.blood`). No existing pass provides content interning, whole-program read-only sharing, or COW for equal constant arrays/hashes.

**Implementation sketch.**
- Add a check-stage intern pass over `Program.nodes`, templates, hash keys, and `array_constants`; key strings by bytes, arrays by element bytes, hashes by ordered literal pairs.
- Emit one bank table in generated Blood; rewrite only provably immutable consumers. Exclude `Buffer`, unknown calls, threaded pools, and externally visible mutable handles.
- Extend `array_pool.blood`’s escape/effect accounting with a no-mutation proof; reuse `ArrayEffect.escapes`, `fresh_value`, and object alias tracking to gate array/hash sharing.
- For shared mutable constants, add a `shared` bit to `RArray`/dict storage and copy before mutation only after object-uniqueness proof; otherwise allocate fresh at the literal site. Route writes through existing `array_write`/`array_set` helpers.
- Report pooled bytes and shared sites through pass `explain`/viewer output; keep a fresh-allocation fallback for every rejected proof.

**Prior art / evidence.**
- Ruby’s `opt_str_freeze` reuses the compiler’s frozen string and skips `dup` only when `String#freeze` is unmodified; `frozen_string_literal` emits `putobject` instead of `putstring` ([byroot](https://byroot.github.io/ruby/performance/2025/10/28/string-literals.html)).
- Ruby PR #11406 adds `opt_ary_freeze`/`opt_hash_freeze` and a preallocated global empty frozen array/hash, confirming frozen literal containers are a real allocation win ([ruby/ruby#11406](https://github.com/ruby/ruby/pull/11406)).
- Swift implements array/set COW through `is_unique`/`Builtin.isUnique`, and its optimizer must preserve aliasing and mutation constraints around uniqueness checks ([SIL ARCOptimization](https://github.com/swiftlang/swift/blob/main/docs/SIL/ARCOptimization.md)).
- Hermes packs duplicate and overlapping strings into one consecutive storage table for bytecode size, explicitly separating storage packing from runtime object identity ([ConsecutiveStringStorage.cpp](https://github.com/facebook/hermes/blob/main/lib/BCGen/HBC/ConsecutiveStringStorage.cpp)). [inference] hgb would similarly gain binary/source-size savings even where Blood’s backend already merges string rodata.

**Risks and verification.** COW keyed only by handle count can split aliases of the same array and violate Ruby semantics; require object-identity proof or restrict sharing to read-only values. Mutation through builtins or unsupported methods must default to escape/fresh allocation. Differential tests should cover equal literals mutated independently, aliases of one constant array, hash keys, threaded programs, and `--enable-frozen-string-literal`; inspect generated source, binary size, and allocation counts.

**Impact / effort.** Moderate payoff from string/key dedup and read-only arrays; high confidence for immutable strings, medium for arrays, low-medium for COW. Medium effort for the bank; high if runtime COW is required.

**Open questions.** Does Blood already merge string literals in rodata, making hgb interning mostly source-size only? Can object-identity uniqueness be proven for constants without whole-program alias analysis outside `value_objects.blood`?

**Sources.**
- [Frozen String Literals: Past, Present, Future?](https://byroot.github.io/ruby/performance/2025/10/28/string-literals.html) — frozen literals avoid per-use duplication; interning trades CPU for memory.
- [ruby/ruby#11406](https://github.com/ruby/ruby/pull/11406) — optimized frozen array/hash literals and shared empty frozen containers.
- [Swift SIL ARCOptimization](https://github.com/swiftlang/swift/blob/main/docs/SIL/ARCOptimization.md) — COW depends on uniqueness checks and alias-aware optimization.
- [Hermes ConsecutiveStringStorage.cpp](https://github.com/facebook/hermes/blob/main/lib/BCGen/HBC/ConsecutiveStringStorage.cpp) — content/suffix packing for string tables.

Skipped running builds or inspecting Blood’s backend rodata lowering; COW feasibility depends on that and on hgb’s alias precision.

---

## 19 — Build-time frozen constants and pre-parsed interpreter images

**Mechanism.** Instead of re-running initialization on every process launch, move provably immutable program data into build-time constants and read-only tables, and precompute interpreter front-end state at build time. Only dynamic initializers remain eager or runtime-evaluated. This is a narrow, Blood-friendly version of heap snapshotting: static data and tokens are baked into the executable; mutable runtime state is never snapshotted.

**Why hgb / novelty.** Native `main` currently constructs `Constants {}` with `.None` slots (`src/emit/constants.blood:5-14`, `src/emit/compiler.blood:596`) and fills them at runtime (`src/emit/compiler_statements.blood:57`). `literal_constant` only accepts integer arrays and primitive literals (`src/syntax/parser.blood:511-557`), while every `p.array_constants` entry is JSON-encoded into source and rebuilt per launch with `array_dense(...)` (`src/emit/compiler.blood:598-600`). The Blood interpreter starts by building core namespaces/constants (`ruby_install_core`, `src/check/features.blood:187-193`), reads source at launch, and lexes lines lazily through a runtime-only 128-slot cache (`src/runtime/evaluate.blood:5-35`). No existing pass targets startup allo…

**Implementation sketch.**
- Extend literal-constant detection to closed expressions over strings, booleans, floats, nested arrays/hashes and frozen collections; emit them as static read-only tables instead of `Option<T>` slots.
- Keep dynamic constants eager and ordered: the comment in `src/emit/constants.blood` explicitly permits calls while a later constant is still initializing. Do not lazily initialize those.
- Deduplicate repeated literal strings/arrays across `p.array_constants` and text nodes; fall back to runtime construction when mutation, aliasing, size or target limits block freezing.
- In generated profiled executables (`src/profile/profile_emit.blood`), embed pre-tokenized per-line `DecodedLine` data keyed by exact source hash; lazily materialize it and fall back to `ruby_line` when disk bytes differ.
- Report frozen bytes/counts through `--inspect --optimizations`; validate with `--diff` and launch-time/RSS harnesses.

**Prior art / evidence.**
- GraalVM Native Image runs selected initialization at build time and snapshots the heap after points-to analysis; startup is reduced when initialization is significant.
- V8 startup snapshots deserialize a prepared heap; lazy deserialization defers unneeded regions to cut memory, and Node.js externalizes startup strings.
- Chromium’s relocations playbook moves large constant tables out of `.data.rel.ro` into `.rodata`, because pointer relocations delay launch.
- Prelink cuts dynamic-linking startup by fixing library bases, though at the cost of ASLR; relevant only as evidence that precomputed layout can reduce startup work.

**Risks and verification.** Preserve constant-initialization order and trap behavior for uninitialized reads; `--diff` must cover constants read from methods during later initialization. Mutation analysis must reject arrays/strings that are written, escaped or aliased before freezing. Measure launch time and RSS separately from binary size: relocations may trade for load cost; require repeatable gains against the repo’s 5% acceptance threshold.

**Impact / effort.** Expected payoff: small absolute savings (tens–hundreds of µs) concentrated in interpreter and literal-heavy launch-dominated runs; low confidence until profiled. Rough effort: medium (pass + emitter + interpreter cache format). 

**Open questions.**
- Can Blood emit compound immutable constants without loader relocations, or does a runtime decode keep the cost?
- How much of the ~1–3 ms launch budget is OS/loader time versus `Constants`, `array_dense`, core VM bootstrap and lexing?

**Sources.**
- [Initialize once, start fast: application initialization at build time](https://dl.acm.org/doi/10.1145/3360610) — build-time initialization plus heap snapshotting in GraalVM Native Image.
- [V8 custom startup snapshots](https://v8.dev/blog/custom-startup-snapshots) — deserializing a prepared heap avoids rebuilding startup state.
- [V8 lazy deserialization](https://v8.dev/blog/lazy-deserialization) — deferring snapshot sections reduces startup memory work.
- [Chromium relocations playbook](https://chromium.googlesource.com/chromium/src/+/main/docs/speed/binary_size/relocations_playbook.md) — static tables in `.data.rel.ro` cost startup relocations; prefer `.rodata`.
- [Prelink paper](https://people.redhat.com/jakub/prelink/prelink.pdf) — fixed layouts accelerate dynamic-link startup.

Skipped: benchmarking the 1–3 ms launch budget to split OS time from hgb initialization; risk: constant-ordering and mutation semantics must be guarded carefully.

---

## 20 — Points-to and alias analysis for Ruby references and mutable objects
**Mechanism.** Build a flow-sensitive, field-sensitive points-to relation over abstract heap objects keyed by `(allocation site, field name)`, with a small context abstraction (1-call-site + receiver type) for callees. Because hgb has fixed class fields and one concrete signature per method, the field lattice is finite and largely pre-computable from `p.classes`, unlike JavaScript's open property bags. Computed once before `Passes`, it yields alias sets for arrays (`Push`/`Write`), hashes (`Dict`), ivars (`Field`/`SetField`), and `Dup` copies, which then parameterize existing kill/forward logic instead of the current whole-pool invalidation.

**Why hgb / novelty.** Existing machinery only tracks coarse identity: `src/passes/optimize.blood` has `Access { array, index }` and `Passes.facts` slot identities but comments "Unknown aliases may refer to the same object, so kills apply to the entire pool" (`invalidate`). `src/passes/arena.blood` uses `PoolGraph` of field types and treats any `SetField`/store as a publication barrier (`collect_batches`); `discards_in` bails on any `Buffers`/object-field container. `src/passes/liveness.blood` only kills dead `Float` locals (`FloatUses`), conservatively over all branches/calls/backedges. `src/drive/visibility.blood` computes aliases purely syntactically for stable bindings (`sight_storage`), stopping at any `v.stores` slot — a real analysis removes that rest…

**Implementation sketch.**
- New `src/check/points.blood`: flow-sensitive worklist over statements; abstract objects per `.New`/`.Call`/`.Dup`/`.Array`/`.Filled` site; edges for `Store`, `SetField`, `Push`, `Write`, params, returns, and fields.
- Context: summarize each method once per (receiver abstract type, argument alias pattern bucket), not full k-CFA; recursion folds to top.
- Expose `aliases(a, b)` and `must_not_alias` queries to `Passes`; replace whole-pool `invalidate` (optimize.blood) and widen `ArenaLoop`/`PoolGraph` allowed writes and `Arena.batches` publication tests.
- Extend `liveness.blood` dead-def analysis beyond `.Float` to reference fields/locals when no aliasing read or escaped object observes them.
- Keep existing conservative fallback when analysis is `Top`/missing; explanation via `Passes.report` and `visibility.blood` alias rows.

**Prior art / evidence.**
- JSAI/points-to for JavaScript shows field-sensitive abstract objects plus property sensitivity are tractable in dynamic languages, but O(N⁴) worst-case for Andersen-style with field access; correlation tracking addresses precision/cost tradeoffs.
- Sridharan et al. correlation tracking (`ecoop2012.pdf`) demonstrates precision gains on real JS object programs.
- "The road not taken" (OOPSLA 2022) reports alias-based optimizations missed by production compilers, favoring context-sensitive interprocedural alias analyses.
- Partial escape analysis/scalar replacement (Stadler et al., CGO 2014) shows per-object allocation sinking pays off when escape is path-sensitive. `[inference]`

**Risks and verification.** Must handle aliasing through params, returns, fields, `Dup`, arrays-of-objects, and recursive calls without unsound no-alias claims; guard with dynamic-typing edges (`MaybeObjects`). Differential testing: run optimized vs `PassOptions` all-false outputs on synthetic alias/field programs and existing pass test suite. Recursion/cycles need widening.

**Impact / effort.** High precision gains for DSE, arena sinking, and load/store reordering; medium confidence without prototyping; medium-high effort (worklist + summaries + integration).

**Open questions.** Should context be object-sensitive only for loop allocations to bound cost? Which client gives first measurable payoff — dead field stores or per-object arena truncation?

**Sources.**
- https://cseweb.ucsd.edu/~d1jang/paper/sac09.pdf — JavaScript points-to with abstract objects and properties.
- http://www.franktip.org/pubs/ecoop2012.pdf — Correlation tracking improves field-sensitive JS precision.
- https://plg.uwaterloo.ca/~olhotak/pubs/cc06context.pdf — Empirical comparison of context sensitivities (1-call-site vs object-sensitive).
- https://dl.acm.org/doi/10.1145/3563316 — Alias-analysis-driven optimizations missed in practice.

Skipped: full text of arena.blood past line 223 and any runtime representation details of object pools; risk is that arena's batch truncation already subsumes finer per-object sinking, limiting payoff.

---

## 21 — Effect and purity analysis with interprocedural summaries
**Mechanism.** Compute one closed-graph fixpoint assigning each `Function` a bitflag summary: `{reads/writes: params | locals | fields | arrays | globals | files | argv, allocs, may_throw, may_diverge, observable}`. Calls compose summaries; unknown/recursive cycles degrade to the top effect. Consumers are CSE, LICM, DCE and disjointness checks, each gated on the relevant bits.

**Why hgb / novelty.** hgb already contains five ad-hoc, single-question purity predicates with five different limits: `kernel_value`/`private_kernel` (`src/passes/invariant_call.blood:7-66`) accepts only a fixed scalar store loop; `ArrayEffect`/`compute_effect` (`src/passes/array_pool.blood:11-65`) tracks only array freshness; `batch_regions` (`src/emit/batch.blood:35-77`) rejects every non-scalar call; `visitor_pure`/`stable_heap` (`src/check/visitor.blood:59-93`) memoizes only getter-only recursive visitors; `pure_numeric` (`src/passes/liveness.blood:11-22`) drops only Float locals. None is reusable: `fold.blood` folds literals only, `optimize.blood:59` `invalidate()` kills all facts on any unknown call, and `visibility_expr.blood:10-16` is a hand-written…

**Implementation sketch.**
- Add `EffectSummary` to `Program`; build in a new check/analysis module, or extend `ArrayEffect` (`array_pool.blood:45`) into the shared recursive fixpoint (memoize-then-downgrade cycle handling already exists there).
- Seed builtins from one table; replace `sight_builtin` in `visibility_expr.blood` and fold the `kernel_value`/`visitor_pure`/`arrays_read_only` predicates into it.
- Wire consumers: `fold` may fold calls whose summary is `pure & total`; `invariant_call`/loop passes may hoist calls whose summary only reads invariant args; `forwarded`/`optimize.blood` versioning can skip pure calls; `liveness` can DCE unused pure calls (not just Float locals); DCE must also reject `may_diverge`/`may_throw` calls.
- Parallel/worker: `check_threads` (`src/check/threads.blood:38`) and `batch_regions` replace whole-program "read-only shared data" with per-call write-set disjointness; expose inferred summaries through `--inspect --effects` (`semantic_diff.blood:67`) and `choose_pass`/`PassOptions` (`optimize.blood:3`).

**Prior art / evidence.**
- Bear's IR effect catalogue separates read/write/alloc/free/throw/terminate bits and warns that missing terminate is unsound for DCE/LICM (https://bernsteinbear.com/blog/compiler-effects/).
- Julia's `Compiler/src/effects.jl` (~10 bits: `effect_free`, `nothrow`, `consistent`, `inaccessiblememonly`, `noub`, `nortcall`, …) inferred by abstract interpretation and used for DCE, inlining, CSE/LICM — closest production analogue.
- MLIR models read/write/allocate/free/unknown per resource; its rationale ties effect to resource to speculation legality (https://mlir.llvm.org/docs/Rationale/SideEffectsAndSpeculation/).
- Salcianu–Rinard/Madhavan purity summaries; DPJ effect regions prove region disjointness for parallel scheduling.
- `[inference]` hgb's closed call graph means no alias/points-to layer is needed beyond parameter-vs-field/array-index granularity, unlike JS/Java analyses.

**Risks and verification.**
- Ruby traps: checked integer overflow/div-by-zero, `Integer` reading ARGV, `Thread.pass` observability, heap mutation through aliases (`var` param in `private_kernel`, `src/passes/invariant_call.blood:26`). Treat any unknown builtin or `Send`/polymorphic dispatch as full effect.
- Divergence: removing/hoisting a pure-but-divergent call changes semantics; require a `may_diverge` bit and never DCE those.
- Verify with focused pass tests (`optimize_tests.blood`, `array_pool_tests.blood`) plus CRuby differential `--diff` cases per proof/refusal, matching `docs/plans/compiler-optimizations.md` acceptance criteria.

**Impact / effort.** High (unlocks call CSE/LICM, pure-call DCE, relaxed worker/batch eligibility); confidence medium-high (mechanical analysis, but replacing four existing predicates risks regressions); effort medium-large.

**Open questions.**
- Bitflag union vs. per-location `(read,write)` sets once object fields matter; aliasing is the main precision cliff.
- Should summaries be context-sensitive per call site (e.g., arg-locality bit `inaccessiblememonly`) or is a function-level summary sufficient for the targeted loops?

**Sources.**
- https://bernsteinbear.com/blog/compiler-effects/ — IR effect-kind catalogue; terminate/throw bits matter for DCE/LICM.
- https://github.com/JuliaLang/julia/blob/master/Compiler/src/effects.jl — real interprocedural purity bitset and its optimizations.
- https://aviatesk.github.io/posts/effects-analysis/index.html — how Julia infers and consumes effects.
- https://mlir.llvm.org/docs/Rationale/SideEffectsAndSpeculation/ — resource-scoped effects and speculation legality.
- http://lara.epfl.ch/%7Ekandhada/purityAbstInt.pdf — interprocedural purity/side-effect summaries.
- https://dpj.cs.illinois.edu/DPJ/Publications_files/DPJ-OOPSLA-2009.pdf — read/write region effects for deterministic parallelism.

Skipped: no pass was built or benchmarked, and I did not audit `src/emit/value_objects.blood` type-alias rules for field granularity. Risk: the summary table must stay conservative for any builtin or `Send` not explicitly classified, or a wrong "pure" bit turns into silent miscompilation.

---

## 22 — Whole-program dead method, class, and runtime-helper elimination with dynamic guards

**Mechanism.** Build a closed-world reachability graph from entry roots (`p.main`, runtime constants, threaded workers, and visitor/export entries), traversing static `.Call`, resolved `.Send`, `.New`, and class/field uses. Prune unreachable functions, classes, fields, and the Blood runtime support blocks they require. Any computed dispatch (`send`, `public_send`, `method_missing`, `eval`, `const_get`) is a dynamic barrier: either mark all candidate methods/classes live or reject with a source position.

**Why hgb / novelty.** `host/rails/project.rb` already lazily links only statically reached methods from the entry file, and `src/drive/project.blood` compiles that linked source. But for ordinary `hgb` programs, `src/emit/compiler_functions.blood:80-163` emits every parsed function, and `src/emit/compiler.blood:254-274` emits a pool/struct for every class; only `unused_text` fields are skipped (`compiler.blood:494-504`). Worse, `generate` selects runtime helpers by scanning every node in the program (`compiler.blood:528-600`), and `infer`/`program_types` (`src/check/visitor.blood:1-47`) type all dead methods, letting them widen shared field/collection types. Existing `dead_floats` (`src/passes/liveness.blood:51-78`) is local value liveness only.

**Implementation sketch.**
- Add `src/passes/reachability.blood` before emission: root `p.main`, constructors of live classes, and functions referenced by `Call`/`New`/runtime constants. Use conservative name-based `.Send` edges during inference, then refine with inferred receiver classes and iterate to fixed point.
- Detect dynamic barriers in parser/frontend (`host/rails/project.rb:resolve`): literal `send(:name)` becomes an edge; nonliteral calls set a “whole program live” guard or return `Unsupported`. `method_missing`/`define_method` with nonliteral names also trip the guard.
- Rewrite `Program.functions`, `classes`, and node tables to live-only indices; prune fields only when the constructor’s initializer evaluation order/effects are preserved (already documented in `compiler.blood:492-496`). Drop class structs and `Objects.pool$c` members with no live types.
- Derive feature flags (`arrays`, `floats`, `collections`, `has_builtin`, `needs_inspect_text`) from the live node set so unused `*_SUPPORT` blocks disappear.
- Surface eliminated methods/classes in `project_proof`/viewer summaries for review; leave `tools/check.sh:38` `blood lint --dead` as validation of hgb itself.

**Prior art / evidence.**
- Spinel’s open-walk analysis explicitly makes every program method reachable when a computed `send` cannot be resolved (`dyn_all`) — the conservative dynamic guard pattern (`matz/spinel`, PR 14553).
- Necropsy and Backburn build Ruby call graphs with framework roots and explicit uncertainty blockers (`ydah/necropsy`, `sophiedeziel/backburn`).
- Go’s `deadcode` uses RTA from `main` for reachability; GraalVM Native Image compares RTA with points-to analysis for closed-world pruning (`go.dev/blog/deadcode`, `arxiv.org/abs/2308.16566`).
- `[inference]` Dart AOT precompiler clears dead classes/symbols after AOT compilation; hgb can prune before Blood codegen more cheaply.

**Risks and verification.**
- `Send` dispatch is receiver-type-dependent; pruning before inference could drop a method later called through a widened type. Use the two-phase conservative-then-refine pass and fail closed on unknown receivers.
- Dropping fields must not remove initializer side effects or change `New` field ordering; verify with existing examples plus differential `--diff` runs.
- Check generated code size/helper counts and prove no behavior change on `examples/`, Rails project tests, and `tools/check.sh`.

**Impact / effort.** Expected payoff: smaller generated Blood, faster Blood compile/lint, fewer runtime helpers and type widenings; confidence: medium-high for closed programs; rough effort: medium (new pass + emitter/type integration).

**Open questions.**
- Should hgb reject nonliteral dynamic dispatch outright, or emit one guarded dispatch table when a dynamic site is present?
- How should project-mode linking and compiler reachability share one call-graph/barrier model to avoid duplicate logic?

**Sources.**
- [Spinel limitations and computed-send reachability](https://github.com/matz/spinel/blob/master/docs/limitations.md) — documents `method_missing` dispatch and computed sends making all program methods candidates.
- [Spinel PR 14553: computed send waits on receivers](https://github.com/matz/spinel/pull/14553) — concrete `dyn_all` whole-program barrier for dynamic sends.
- [Necropsy: hybrid Ruby dead-code detection](https://github.com/ydah/necropsy) — call-graph roots, evidence, and explicit uncertainty blockers.
- [Backburn: reachability from Ruby entry points](https://github.com/sophiedeziel/backburn) — Prism-based reference graph rooted at framework entry points.
- [Go deadcode / RTA](https://go.dev/blog/deadcode) — closed-world reachability from entry symbols.
- [GraalVM Native Image RTA vs points-to](https://arxiv.org/abs/2308.16566) — precision tradeoffs for closed-world reachability.

Skipped running builds/tests (read-only assignment; no shell). Main risk is unsound pruning under dynamic Ruby dispatch; the guard must default to “all live” or reject.

---

## 23 — Proof-cone trace partitioning with relational loop widening

**Mechanism.** Carry a small relational abstract state through the branch proof search: product of `ConstraintValue` (mask/range/disequality/parity) and a sparse difference-bound graph over only locals referenced by unresolved guards. Keep concrete trace partitioning only where a disjunction is needed, widen loop headers with thresholds taken from guards/updates, and prune a path when its state is subsumed by another at the same program point. Excluded arms receive a replayable refinement chain instead of only a reachability boolean.

**Why hgb / novelty.** `src/verify/paths.blood` tracks only two locals with nil/false/truthy bits (`PathFact`), evicts the rest, and `path_truth` evaluates only literal comparisons; loops become back edges in an exhaustive 50k-state BFS, so relational guards and loops are mostly "unknown". `src/verify/constraints_domain.blood` already has intervals, `except` holes, pairwise order masks and merge, but `constraint_merge` drops one-arm facts and `constraints.blood` analyzes loops from an arbitrary iteration by forgetting state—so those facts never become proof-checker invariants. `visitor.blood` lowers `.Narrow` identically to `.Read`, while `visibility.blood`'s `sight_guard` explains only equality-at-a-point, not range facts; `proof_graph.blood` renders reache…

**Implementation sketch.**
- Refactor the `ConstraintState` lattice into a reusable module; add sparse DBM/order paths and guard transfer (`i + 1`, `%`, `abs`) rather than a new domain.
- Add a live-guard cone: track only slots used by future branch conditions or their affine updates; join intersects facts and drops relations not shared, like `constraint_merge`, but retain arm-local partitions while a pending guard cone needs them.
- Seed loop widenings from integer literals in the condition/body and step deltas; cap iterations, widening to unknown on failure. Update `PathAnalysis`/`path_cause` so exclusions cite the invariant and guard IDs.
- Gate numeric reasoning on provable `.Int` (check pass, or syntactic `Integer`/`ArgInt` origins); flush on arbitrary sends, aliasing mutations and shadows/captures, mirroring `constraint_forget` and overflow-safe `constraint_shift`.
- Surface certificates in `proof_graph.blood` and `visibility.blood` guard rows; leave `visitor.blood` emission unchanged unless a later pass consumes proven dead arms.

**Prior art / evidence.**
- Trace partitioning enables control-driven path precision at tunable cost; value partitioning refines individual values for dynamic languages.
- Sparse DBM/octagon algorithms avoid dense closure cost; disequality-extended DBMs prove `i != j` facts relevant to array indices.
- Threshold widening is standard in Astrée to synthesize bounded loop invariants instead of diverging.
- Labeled union-find abstractions generalize equality/disequality tracking. `[inference]` These support the mechanism, not hgb's specific guard-cone merge.

**Risks and verification.** Ruby `==` dispatch can cross Integer/Float; master requires Integer-proven operands. Path analysis runs before `program_types` in `project_proof.blood`, so pre-type proof must stay syntactic or invoke checking first. Differential-test new exclusions against the interpreter and ensure failed widening always reports "possible".

**Impact / effort.** Payoff: high—relational and loop exclusions previously invisible. Confidence: medium. Effort: medium-high.

**Open questions.** Should cones reuse `visitor`'s typed IR or stay in `verify`? How many partitions before widening dominates?

**Sources.**
- [Trace partitioning](https://dl.acm.org/doi/10.1145/1275497.1275501) — partitions paths under analyst control to bound explosion.
- [Value partitioning](https://drops.dagstuhl.de/storage/00lipics/lipics-vol166-ecoop2020/LIPIcs.ECOOP.2020.16/LIPIcs.ECOOP.2020.16.pdf) — lightweight relational precision for dynamic languages.
- [Sparse DBMs](https://seahorn.github.io/papers/split-dbm-sas16.pdf) — sparse relational closure for scalable zones.
- [DBM + disequalities](https://dl.acm.org/doi/10.1007/978-3-540-69738-1_20) — disequality facts and aliasing implications.
- [Astrée](https://www.di.ens.fr/~mauborgne/publi/astree-esop05.pdf) — widening/thresholds in production abstract interpretation.

Not checked: no tests or benchmarks run (read-only); risk is overfitting transfer functions to hgb's Ruby subset and missing dynamic dispatch effects.

---

## 24 — Sealed literal-dispatch graph

**Mechanism.** Build a whole-program call graph after inference/linking. Direct `.Call`/`.Send` edges use `method_id`; reflective sites (`send`, `public_send`, `__send__`, static `define_method`) get RTA-style edges from literal name sets (symbols/strings and literal arrays/hashes walked by `each`/`map`), intersected with methods on the receiver's inferred class. `method_missing` adds a hook edge only after a miss. Nonliteral names, `eval`, `binding`, callbacks/autoload, or dynamic definitions create a synthetic **open** node; methods reachable from it are unsealed and excluded from interprocedural facts. `Poly` receivers union over instantiated classes with the name.

**Why hgb / novelty.** `src/check/infer.blood` assigns one `Type` per node and `src/check/infer_statements.blood:337-350` resolves each `.Send` to one class method; `src/emit/compiler.blood:66-70` reads `method_id`, but no shared call graph exists and passes inspect callees ad hoc (`src/passes/invariant_call.blood:3-31`, `src/emit/value_objects.blood:243-255`). `src/drive/project.blood` delegates to `host/rails/project.rb`, which rejects dynamic receivers/namespaces (`project.rb:113-170`); `host/rails/bugs.rb:48-62` skips dynamic owners/scopes and `src/verify/redundancy.blood:155` abandons `eval`/`binding`. Hgb's closed world and lack of inheritance make receiver-aware RTA cheaper than CHA; no existing pass enumerates literal names or propagates reflection b…

**Implementation sketch.**
- New analysis after `infer`/linking: nodes are `(class, method)` plus `Open(name, location)`; direct edges via `method_id`.
- RTA closure from `main` and linked Rails entry points; only instantiated/singleton classes; literal names from literals and literal collection iteration. `method_missing` remains unsupported in AOT; runtime/`verify` model only hooks present on candidate classes.
- Barrier propagation from `eval`, `binding`, computed `send`, dynamic `define_method`, `const_get`, unresolved `method_missing`; monotone.
- Consumers: interprocedural effects for `arena`/`ObjectUses` and pure-kernel checks only in sealed SCCs; `verify` marks reflective calls REVIEW rather than resolving them; optional literal-`send` resolution in `host/rails/project.rb`. Gate with a pass flag and inspection counts.

**Prior art / evidence.**
- Spinel bakes its method table at compile time and dispatches computed `send` over names held in literals/defs, refusing `eval`; `method_missing` uses known receiver classes and bails above 16 candidate classes. [direct]
- Roundhouse lowers dynamic `send` to a static `case` only when the full literal name set is provable, otherwise leaves a residue because an incomplete arm would turn a legal dispatch into a raise. [direct]
- JS call-graph studies report dynamic property access as the leading cause of missed edges and show complementary algorithms cover 99% of true edges at 98% precision. [direct]
- A Ruby thesis combining method-name static edges with test traces removed about 70% of conservative edges on a large app. [direct]

**Risks and verification.**
- Incomplete literal sets (interpolation, `to_sym`, config/input) are unsound; fail closed to an open node and differential-test sealed/open programs with CRuby.
- Definition order, visibility, callbacks and Rails autoload can add methods after linking; include them as barriers. Validate edges against runtime dispatch traces and `--diff` with the analysis on/off. Skipped: no build/test execution (read-only).

**Impact / effort.**
- Expected payoff: medium-high for literal `send` and effect proofs; modest on today's closed AOT corpus, larger for verifier precision.
- Confidence: medium.
- Rough effort: high.

**Open questions.**
- Per-site name sets (precise) or a per-program name universe (handles computed names, overapproximates)?
- Model `method_missing` in runtime/`verify` first, or only finite AOT hooks?

**Sources:**
- [Spinel limitations](https://github.com/matz/spinel/blob/master/docs/limitations.md): whole-program AOT dispatch rules, literal-name sends, eval/`method_missing` limits.
- [Roundhouse send_dispatch.rs](https://github.com/rubys/roundhouse/blob/9a05c73a/src/lower/send_dispatch.rs): proof-obligated literal name-set enumeration with residue fallback.
- [Chakraborty et al., missing JS call-graph edges](https://arxiv.org/abs/2205.06780): dynamic property access dominates missed edges; root-cause quantification.
- [Antal et al., JS call-graph comparison](https://arxiv.org/abs/2405.07206): complementary algorithms improve edge recovery at high precision.
- [Pereira, test-case-based Ruby call graphs](https://lume.ufrgs.br/bitstream/handle/10183/134355/000988394.pdf?sequence=1): runtime profiles prune ~70% of name-based conservative edges.

---

## 25 — Digest-gated summary cache for incremental, parallel analysis

**Mechanism.** Cache static-analysis artifacts as content-addressed sidecars, keyed by BLAKE3 over compiler version, mode options, source bytes, and transitive dependency/interface digests. Recompute a unit only when its key changes; if a recomputed summary digest matches the previous one, stop propagating invalidation (early cutoff). Run independent units (audit files, per-file Prism extraction) through a bounded worker pool, then merge and sort deterministically.

**Why hgb / novelty.** `src/drive/native_cache.blood` only caches the final executable, keyed by emitted Blood code, flags, toolchain/environment, and target. `src/drive/audit.blood` re-parses and re-proves every independent file serially; `host/rails/project.rb`, `host/rails/extract.rb`, `src/drive/bug_dependencies.blood`, and `src/verify/summaries.blood` rebuild whole-project analyses from scratch each invocation. hgb's restrictions—no reopening, no inheritance, one concrete signature per method—make per-file and per-method summaries unusually stable, so this is more tractable here than in general Ruby.

**Implementation sketch.**
- Add a cache module modeled on `native_cache.blood` (atomic write, tagged key, bounded slot, fail-open on I/O or corruption) storing `AuditFile`, extracted `BugInput`, and linked-file fragments with dependency digests.
- In `audit_project`, dispatch independent `.rb` files to a bounded process pool (spawn `hgb` internal mode or threads within `src/check/threads.blood` limits), merge by path, and cache each `audit_file` result.
- In `host/rails/project.rb`, emit per-file interface digests (class/method/constant signatures) plus unit fragments; reuse unchanged fragments when the static `require_relative` closure is unchanged.
- For `verify`/`summaries`, topologically order dependency SCCs; skip recomputation when callee signature digests and body digest are unchanged.
- Include cache hit/miss counts only in optional diagnostics; never alter proof output or exit codes.

**Prior art / evidence.**
- Build Systems à la Carte documents Shake's early cutoff: unchanged task results stop dependent rebuilds ([paper](https://ndmitchell.com/downloads/paper-build_systems_a_la_carte_theory_and_practice-21_apr_2020.pdf)).
- Salsa's red-green algorithm tracks query dependencies and reuses memoized values across revisions ([docs](https://salsa-rs.github.io/salsa/reference/algorithm.html)); rust-analyzer adds durable persistence ([blog](https://rust-analyzer.github.io/blog/2023/07/24/durable-incrementality.html)).
- Scope-graph incremental type checking reports modular reuse without hand-written incrementalization ([DOI](https://doi.org/10.1145/3563303)).
- Parallel query systems explore demand-driven parallel incremental compilation ([thesis](https://www.diva-portal.org/smash/get/diva2:1783240/FULLTEXT01.pdf)).
- `[inference]` hgb's fixed-signature model admits simpler per-method invalidation than these general systems.

**Risks and verification.**
- Stale results if keys omit dependency closures, analysis limits (`max_states`), host/Prism version, or schema/config inputs; hash full transitive inputs and reuse `native_cache`'s toolchain/env validators.
- Compare cache-off vs cache-on outputs across `test/projects/native_cache.rb`, `project_tests`, `audit_tests`, `cache_witness_tests`, and `summaries_tests`; archive hit/miss counters to verify partial-project changes invalidate only affected units.
- Ensure parallel merges preserve existing sorting and diagnostic text; fail open to normal computation on cache errors.

**Impact / effort.** Payoff: high for repeated Rails/project checks and large audit directories; low for cold one-shot builds. Confidence: medium `[inference]`. Effort: medium-high.

**Open questions.**
- Store lightweight extracted fragments vs. full Prism AST JSON?
- Process pool vs. thread pool given current `Thread.new` constraints?

Not checked: no runtime latency measurements or cache implementation; cache gains for this repo are inferred, not observed.

**Sources:**
- [Build Systems à la Carte](https://ndmitchell.com/downloads/paper-build_systems_a_la_carte_theory_and_practice-21_apr_2020.pdf) — early cutoff and dynamic dependencies.
- [Salsa red-green algorithm](https://salsa-rs.github.io/salsa/reference/algorithm.html) — dependency-tracked memoized queries.
- [Durable Incrementality](https://rust-analyzer.github.io/blog/2023/07/24/durable-incrementality.html) — persisted incremental analysis.
- [Incremental type-checking for free](https://doi.org/10.1145/3563303) — scope-graph-derived incremental checking.
- [Parallel Query Systems](https://www.diva-portal.org/smash/get/diva2:1783240/FULLTEXT01.pdf) — parallel demand-driven incremental compilation.

---

## 26 — Bounded typed e-graphs over emission plans
**Mechanism.** Build a small e-graph per pure expression region and eligible loop summary, seeded from `Program.nodes`, with e-nodes for typed `Expr` operators plus emission plans (`AffineAdvance`, `PeriodicDelta`, `ClosedForm`, `Tabulate`, `Unroll`, `ReserveBytes`, `SplitMask`). E-class analyses carry range/sign/modulus, purity, alias/observer-safety, and loop trip-count facts, so conditional rewrites fire only when proofs hold. Extraction chooses the cheapest Blood plan under one cost model instead of trusting fixed pass order.

**Why hgb / novelty.** Existing `fold`, `affine`, `range_sum`, `series_math`, `modular_fold`, `text_fast` and `scalar_updates` are one-way recognizers with independent flags in `src/passes/optimize.blood:19-58`; compositions only work if order happens to match, and `--passes` cannot express competing alternatives. `affine_math.blood` and `series_math.blood` supply closed forms but are called directly by recognizers (`src/passes/affine.blood`, `range_sum.blood`), not compared against loop/unroll/residue plans. An e-graph makes `(x*2)/2`-style conflicts explicit and lets string/array length and append facts compete with scalar rewrites under one cost.

**Implementation sketch.**
- New `src/passes/egraph.blood` after `fold` and type inference (`src/emit/compiler.blood:632`); only pure acyclic scalar/index/length regions and loop bodies with no `.Call/.Send/.SetField` or mutable writes.
- Mirror relevant `Expr` nodes plus plan nodes; import `SlotFact`/effect summaries from `src/emit/compiler_analysis.blood` and existing loop recognizers.
- Rewrites: checked-i64 identities guarded by range proof, residue/modulus rules, length/index equalities, append/reserve/split rules, and loop plan rewrites (closed form ↔ table ↔ unroll ↔ original).
- Extraction: integer cost = estimated iterations × op/copy/trap cost + binary-size penalty; cap unroll/table sizes; deterministic tie-break; log chosen plan and cost through `Passes.explain`/`--inspect --optimizations`.
- No runtime change; emit selected Blood tree. Any viewer/diagnostic path should display the winning e-node path and rejected costs.

**Prior art / evidence.**
- egg’s tutorial shows additive rewrites recover `(x*2)/2` cancellation after a locally tempting `x*2 → x<<1`; e-class analyses enable conditional rules. [observed]
- egglog extraction uses AST-size by default, but custom `:cost` and analysis-derived dynamic costs select cheaper equivalents (matrix-dimension example). [observed]
- Tate et al. (2009) introduced equality saturation to avoid destructive pass-ordering choices; sparse/guided work addresses extraction cost and saturation timeouts. [observed from paper/snippets]
- Metatheory.jl reports performant e-graphs inside a high-level host, supporting a Blood implementation without Rust `egg`. [inference for Blood feasibility]

**Risks and verification.**
- Checked overflow/trap order, floor remainder on negatives, Float NaN/-0, and mutable Buffer aliasing can make rewrites unsound; exclude Float initially and require no-observer/no-alias proofs.
- Bound e-nodes/iterations per region and deterministic extraction; otherwise compile time and hash-order-dependent output break reproducibility.
- Share-costed extraction can select exponential trees unless sharing is costed as let-bindings; verify with scalar/index/string unit rules, refusal cases, CRuby differentials, and pass-disabled binaries.

**Impact / effort.**
- Expected payoff: medium-high for scalar/index/string plan selection; lower for loop plans. [inference]
- Confidence: medium for scoped expression e-graphs; low for full loop/string saturation.
- Rough effort: ~1–2k Blood lines for engine + rules after a ~300–500-line pure-expression prototype.

**Open questions.**
- Do benchmark hot spots actually revisit equivalent expressions across passes, or would an alternatives table around existing recognizers capture most gains?
- Which loop/array/string summaries from `src/check` and emit analyses can be reused as sound e-class analyses without duplicating proof logic?

**Sources.**
- [egg background](https://docs.rs/egg/latest/egg/tutorials/_01_background/index.html) — additive e-graphs, e-class analyses, and extraction basics.
- [egglog cost/extraction](https://egraphs-good.github.io/egglog-tutorial/05-cost-model-and-extraction.html) — default and dynamic analysis-driven cost models.
- [Tate et al., Equality Saturation](https://arxiv.org/abs/1012.1802) — saturation avoids destructive pass-ordering misses.
- [Metatheory.jl](https://arxiv.org/abs/2404.08751) — performant EqSat in a dynamic high-level host language.
- [Sparse extraction](https://dl.acm.org/doi/10.1145/3689801) — extraction tractability and cost tradeoffs on sparse e-graphs.

Skipped building/running a prototype or validating Blood e-graph performance; the main risk is that full loop/string saturation adds semantic-proof and compile-time complexity disproportionate to the remaining wins.

---

## 27 — Pass-local translation validation and interaction fuzzing

**Mechanism.** Have every rewrite emit a witness for its precondition and reference semantics, then validate emitted code independently against a pass-disabled or reference evaluator. Combine bounded symbolic checking of arithmetic guards with property-based differential testing that shrinks failures and catches non-monotone pass interactions.

**Why hgb / novelty.** `src/passes/optimize.blood:55-84` records `choose_pass(..., valid: bool)` while proof functions such as `recurrence`, `progression`, `scan`, and `regions` trust checked internal arithmetic without an independent checker. `src/verify/array_model.blood:163-217` and `src/verify/model.blood:67-79` already show how to exhaustively model a pass and mutation-test its checker (`verify.breaks`), but cover only array facts and expression folding; no other pass is validated against emitted code. `pkg/verify/compare.blood`, `pbt.blood`, and `conform.blood` provide `verify.compare`, `bt1_` shrinking/replay, and refinement, yet `src/passes/*_tests.blood` and `test/optimizations/` use only hand-written cases. `src/drive/compat.blood:69-115` also assu…

**Implementation sketch.**
- Change proof functions to return `PassCertificate` values holding guard facts, checked bounds, and the pre-rewrite reference expression; attach certificates to `choose_pass` decisions and expose them through `--inspect --optimizations`.
- Add a test-time checker: emit SMT-LIB for integer/guard obligations (overflow, division, modulo, bounds), or reuse `pkg/verify` bounded models where guards are finite-state; check equality of outputs and first trap kind.
- Use `verify.check_compare` with structured `std.Tape` generators over the supported Ruby subset; mutate `test/optimizations/*.rb` seeds near guard constants, aliases, sign boundaries, and array lengths.
- Compare `--passes none`, `all`, named subsets, and decision prefixes; replace prefix binary search with `ddmin` over pass subsets plus `PassOptions.limit`, preserving the failing witness.

**Prior art / evidence.**
- Alive2 performs bounded SMT refinement validation without compiler changes, supports LLVM undefined behavior, but may miss bugs when loops or query resources are bounded.
- Alive-mutate mutates structurally valid LLVM IR, optimizes, and validates with Alive2 in one process; it found 33 LLVM bugs (19 miscompilations), showing valid-structure mutation is essential.
- Alive verifies peephole optimizations through SMT and returns counterexamples; hgb's fold model follows this pattern at a very small scale.
- Revive reformulates translation validation as checked proof search, proving loop-containing functions for arbitrary iterations and finding two Alive2 memory-model bugs. [inference] Extending hgb's existing bounded models and verifier is likely cheaper than building an SMT stack.

**Risks and verification.**
- hgb traps are observable behavior, not UB: match stdout/stderr prefix, trap kind, and failure order at `i64::MIN`, `/ -1`, `% 0`, and negative array writes.
- Bounded models and SMT loop unrolling can miss bugs; report `Bounded`, keep the original path when proof fails, and retain every shrunk failure as a regression seed.
- Generated programs must remain inside the Ruby subset; rejected/unsupported inputs must fail visibly rather than silently reducing coverage.

**Impact / effort.** Payoff: catches miscompiled rewrites and unsound interactions before release, with replayable minimized reproducers. Confidence: medium-high for harness reuse, medium for bug yield. Effort: medium (2–4 days for harness; certificates incremental per pass).

**Open questions.**
- Validate against the pre-pass AST or a small typed reference IR?
- Is `--passes limit` monotone today, and which pass pairs interact?

**Sources.**
- [Alive2: Bounded Translation Validation for LLVM](https://users.cs.utah.edu/~regehr/alive2-pldi21.pdf) — refinement checking with SMT, UB-aware, bounded in loops/resources.
- [Alive-mutate: High-Throughput, Formal-Methods-Assisted Fuzzing for LLVM](https://users.cs.utah.edu/~regehr/papers/cgo24.pdf) — structure-aware IR mutation plus translation validation found 33 bugs.
- [Practical Verification of Peephole Optimizations with Alive](https://cacm.acm.org/research/practical-verification-of-peephole-optimizations-with-alive/) — SMT proofs and counterexamples for rewrite rules.
- [Interactive Translation Validation for Real-World Systems](https://arxiv.org/abs/2612.31446) — proof-search decomposition verifies more loop-free and loop-containing functions than Alive2.

Skipped running the compiler or tests; unsound-pass interaction example is inferred until prefix/subset experiments are run.

---

## 28 — Rails route and controller specialization

**Mechanism.** Compile `config/routes.rb` into a Blood dispatch table instead of interpreting `ActionDispatch::Journey` at request time. For anchored, literal-verb routes without dynamic constraints, emit a direct `(method, path) → controller#action` match that fills path params and calls the controller method statically. Fold `*_path`/`*_url` helpers into prefix+segment expressions, drop middleware provably unused by a route (API-only routes without session/cookie access), and specialize the controller/action body through Blood's type checker. Anything unrecognized (constraints, globs, mounts, dynamic routes) falls back to the existing host.

**Why hgb / novelty.** hgb has no route analysis today: `host/rails/host.rb` embeds CRuby/JRuby, `src/runtime/rack.blood` hand-builds a Rack env and calls `APP.call(env)`, and `src/drive/rails.blood` only runs Prism-based enum/worker/flow checks. Rails 8.1 added `Journey::Routes#static_exact_map`, an exact-match hash for literal paths, but it is still built and consulted inside Ruby at boot and still runs the full middleware pipeline and dynamic controller dispatch. Roundhouse ports routes into a generated target-language `Router`, but does not combine route selection with constant-folded helpers and middleware elimination inside a compiler like Blood's. Fusing route recognition with `host/rails/extract.rb` + `src/check/` + `src/emit/` is the unexplored step…

**Implementation sketch.**
- Extend `host/rails/extract.rb` with a Prism pass over literal `routes.rb` DSL (`get/post/...`, `resources`, `namespace`, `scope`); refuse `constraints`, `mount`, dynamic blocks, wildcards. Emit a JSON route table.
- Add a Blood pass or `src/runtime/rack.blood` codegen that turns the table into literal comparisons for fully static routes, splitting `:id` segments once at compile time (no regex, matching Roundhouse's `match_parts` shape).
- In the controller, resolve `params[:id]` and direct method calls statically when the action is a Blood-subset method; otherwise call the existing Ruby host method. Bind `render json:` and status codes to the Rack response without ActiveSupport.
- Recognize `*_path`/`*_url` calls in the checker when their route definition is literal and default host/constraints are absent; otherwise leave the helper call intact.
- Compute the middleware list by parsing `config/application.rb`/`config/environments/*` literals; prune only middleware with no route-visible effect, and keep a runtime guard for `X-Cascade`/`pass` semantics.

**Prior art / evidence.**
- Rails `static_exact_map` keeps precedence with `shadowed?` and only admits anchored, single-verb, constraint-free static paths; this is the proven safe subset.
- Journey optimizations (GTG flattening, byte-level tokenizer removing `StringScanner`/regex) gave ~25–35% router speedups, showing recognition cost is real but bounded; static dispatch removes it entirely.
- Roundhouse's `ActionDispatch::Router` pre-splits `pattern_parts` at table construction and notes 43% of a request spent scanning routes/allocating; typed route rows avoid `untyped` hashes.
- hgb's own `Project` linker already statically resolves explicit methods from source; reusing that for controller actions is [inference] feasible under the scalar subset.

**Risks and verification.**
- Rails precedence, optional `(.:format)`, custom constraints, mounted engines, and middleware side effects can change behavior silently; restrict to conservative literal routes and differential-test responses against `bin/rails` on generated fixtures and pinned apps.
- Controller actions often use ActiveRecord/ERB outside Blood's subset; fallback must preserve exact request handling, not partially emulate it.
- Format handling and `HEAD`/`OPTIONS` semantics need explicit tests; route-helper folding must respect `default_url_options` and script names.

**Impact / effort.** Payoff: large latency/startup win per request for static routes and smaller binaries; confidence: medium; effort: high (parser + codegen + fallback discipline).

**Open questions.** Can the route table be checked against Rails' own `Journey::Routes#static_exact_map` at build time to avoid diverging semantics? Which middleware set is safe to prune without proving applications don't read `request.session` or cookies?

**Sources.**
- [Rails Journey::Routes](https://github.com/rails/rails/blob/main/actionpack/lib/action_dispatch/journey/routes.rb) — `static_exact_map` and `shadowed?` define the safe static-route subset.
- [Rails Action Pack CHANGELOG](https://github.com/rails/rails/blob/main/actionpack/CHANGELOG.md) — short-circuit route matching for static paths.
- [ROFLScaling the Rails Router](https://skipkayhil.github.io/2025/03/09/roflscaling-the-rails-router.html) — Journey allocation/tokenizer work and measured router costs.
- [Roundhouse ActionDispatch::Router](https://github.com/rubys/roundhouse/blob/9a05c73a/runtime/ruby/action_dispatch/router.rb) — static route table with pre-split patterns and numeric constraints.
- [Roundhouse pipeline docs](https://roundhouse-rb.dev/docs/pipeline/fractal.html) — compile-time Rails conventions and effect analysis.

Skipped: I did not inspect every host/rails file or benchmark a route table; middleware pruning feasibility is inferred from Rails' config structure, and no live Rails app was profiled. Risk: route-helper folding and middleware elimination are the least safe pieces if applied beyond literal, constraint-free routes.

---

## 29 — Preload-certified row slabs for ActiveRecord reads

**Mechanism.** Build a catalogue of `db/schema.rb` columns, SQL types, nullability and FKs, plus literal relation shapes (`where/order/limit/pluck`) and plain `has_many`/`belongs_to`. Emit read plans fixing query shape, column order, scalar row layout and preload set. When rows feed a compiled `HgbNative::Batch` method, a generated C/JNI codec packs `ActiveRecord::Result` rows into an `int64` slab, invokes Blood, and serializes once; loops whose association reads lack a preload are rejected or reported as `missing-preload`.

**Why hgb / novelty.** `host/rails/extract.rb` and `bug_indexes.rb` already Prism-parse schema for enum defaults/indexes; `src/verify/insert_witness.blood` parses associations; `flow.rb` detects only constant-receiver `find*` in iterators. None feed columns, types or preload sets into host codegen. `host.rb` still packs Ruby arrays after `pluck`, as `bench/harnesses/rails_batch.rb` exercises; no pass specializes query shape or verifies preloads. Schema-typing the AR-to-native boundary differs from static SQL compilers.

**Implementation sketch.**
- Reuse Prism readers to emit schema digest, association edges and read plans into `app.json`/`native.json`; limit slabs to conventional tables, literal columns, non-null `integer`/`bigint`/`boolean`.
- Extend `host.rb`/`jvm_host.rb` codecs to consume `select_all` rows directly, bypassing `pluck` casting/row arrays; typed structs stay in generated C/JNI layout, preserving Blood's scalar ABI.
- Carry preload sets through relation chains, assignments and ivar/helper channels; at `each/map/find_each`, every feeder must cover the accessed association; report checked/opaque coverage.
- For preloaded scalar loops, group child rows by parent key and widen the slab; reject `through`, polymorphic, scoped, STI and callback cases. Guard on schema digest, column order and adapter casts; fall back and expose via `--inspect --optimizations`.

**Prior art / evidence.**
- Rails guide: `preload` issues separate queries, `eager_load` a LEFT JOIN; ordering and semantics must survive.
- Rails PR #60801 skips `RowLayout`/column lookups when result columns match model attributes in order: 13 columns allocate 5 vs 7 objects; one-row rate 169,750→238,054 calls/s (no JIT).
- sqlc/Seagull derive result structs and parameter types from schema plus query analysis; `[inference]` coupling this to live AR shapes and preload state is novel.
- Roundhouse #64 reports static `missing_preload` over typed chains, 9/10 confirmed after review; false positives came from opaque feeders and instance-level preloadedness.

**Risks and verification.**
- Schema drift, expression/encrypted/serialized columns and adapter casts: fail closed on digest/name/type mismatch; never narrow NULL.
- Preload warnings can false-positive on conditional loops or custom loaders; keep diagnostics opt-in, and test empty parents, missing rows, order and SQL count.
- Differential against `bin/rails` on CRuby/JRuby: identical JSON/DB state and query count; extend `rails_batch.rb` and run the viewer check. No live run here.

**Impact / effort.**
- Payoff: medium-high on list/JSON endpoints; removes pluck casting/row arrays and generic packing while exposing N+1s.
- Confidence: medium; row-layout gain is measured, end-to-end gain `[inference]` unmeasured.
- Effort: medium for one-table int/bool + explicit preloads; high for general plans and fusion.

**Open questions.**
- Trigger: generated helper or `Relation#pluck` interception? Call-site identity must survive metaprogramming.
- Should preload analysis ever auto-inject, given callbacks and conditional access?

**Sources.**
- [Rails Query Interface](https://guides.rubyonrails.org/active_record_querying.html#eager-loading-associations) — preload/eager_load query semantics and N+1 baseline.
- [Rails PR #60801](https://github.com/rails/rails/pull/60801) — shape-matched result rows cut allocations and column lookups.
- [sqlc retrieving rows](https://docs.sqlc.dev/en/latest/howto/select.html) — schema-derived columns and per-query row structs.
- [Seagull SQL→Go](https://seagull.sh/docs/explanation/from-sql-to-go) — schema catalogue and query-shape analysis; static SQL only.
- [Roundhouse #64](https://github.com/rubys/roundhouse/issues/64) — typed static preload diagnostics and precision pitfalls.

---

## 30 — Template IR with escape elision and partial inlining

**Mechanism.** Compile ERB/Haml at build time into a chunk IR: coalesced static HTML, typed dynamic values tagged with escape context (text/attribute/raw), and partial calls. Static runs become one constant; a lower-bound byte count reserves the buffer, and collection partials lower to append loops. Provenance skips escaping for literals, integers, and known-safe values; unknown strings take a scan-first path that appends untouched unless `& < > " '` occurs. Constant-path partials with constant/typed locals inline and specialize, with fallback.

**Why hgb / novelty.** hgb has the substrate: `text_fast.blood` (`render_bytes`, `rendered_chain`, `render_loop`) reserves minimum literal bytes and admits scalar interpolation; `buffers.blood` pools `Buffer`s with `append_text`/`append_piece`/`append_decimal`; `compiler_calls.blood` lowers append chains. These are generic: no template parser, HTML context, safe-value analysis, partial graph, or local specialization. `host/rails/host.rb` only binds service methods via `HgbNative`; `lib/hgb/config.rb:15` rejects ERB, so views stay in CRuby. Unlike Erubi/Herb emitting Ruby plus runtime `ERB::Util.h`, hgb can choose escaping and sizing at compile time.

**Implementation sketch.**
- Parse ERB/Haml in `src/syntax/` into existing AST/template nodes with source positions; reject unsupported constructs with locations.
- Add a safety lattice in `src/check/` plus a host extractor: static HTML, integers, `raw`/`html_safe` safe; unknown values escaped.
- Extend `text_fast.blood`/`compiler_calls.blood`: merge chunks, reserve through `emit_text_reserve`, lower collection partials via `render_loop` (`compiler_statements.blood:246`), inline guarded constant-local partials; report with `--inspect --optimizations`.
- Add `append_html_escaped` in `buffers.blood`: shared encoding check, scan once copying untouched spans, else count/write two-pass, vectorized where `std.bytes` allows.

**Prior art / evidence.**
- `[observed]` Herb v0.10 `optimize: true` rewrites known helper HTML (`tag.*`, `content_tag`, `link_to`) to static HTML at compile time.
- `[observed]` Rails `ActionView::Precompiler` eagerly compiles ~7,000 templates at boot, estimated ~500 MB saved per container; Herb compiles 207 templates in 127 ms vs Erubi 18 ms.
- `[observed]` Erubi #4 replaced `gsub` escaping with `ERB::Util.h`; ruby/erb #27 optimized `html_escape`; Rails #45756 dropped trailing `to_s`—all runtime Ruby fixes.
- `[observed]` Turbohtml `escape.c` counts first to prove a no-op, then writes 16 bytes/step on its 1-byte path; simdjson targets redundant needs-escape scanning plus scalar find with SIMD position finding. `[inference]` Scan-first append cuts common HTML to one copy.

**Risks and verification.**
- Context/version-sensitive escaping (`'` entity, invalid UTF-8, ASCII-8BIT, `nil`, custom `to_s`, `raw`/`html_safe`); keep unknown/helper values escaped.
- Inline only constant-path/literal-local partials; guard template digest or fall back to ActionView.
- Differential-test against CRuby ERB/Rails on Unicode, quotes, invalid bytes, partials, mutable locals; assert reserved bytes are a lower bound, compare output and allocations. No prototype or measurement was run.

**Impact / effort.** Payoff: fewer copies, reallocations, and Ruby escape calls per render `[inference]`. Confidence: medium. Effort: high (parser, safety analysis, runtime escape, Rails hook).

**Open questions.**
- Standalone ERB/Haml compilation or Rails-host view replacement? Which subset?
- How much ActionView helper/collection/`yield` behavior is needed before partial inlining pays off?

**Sources:**
- [Herb v0.10](https://herb-tools.dev/blog/whats-new-in-herb-v0-10) — compile-time helper-to-HTML optimization.
- [Rails PR #57234](https://github.com/rails/rails/pull/57234) — eager ActionView precompilation and memory motivation.
- [Erubi #4](https://github.com/jeremyevans/erubi/pull/4) / [ruby/erb #27](https://github.com/ruby/erb/pull/27) — runtime escaping moved from gsub to `ERB::Util.html_escape`.
- [Turbohtml escape.c](https://github.com/tox-dev/turbohtml/blob/main/src/turbohtml/_c/serialize/escape.c) — no-op counting pass and vectorized writing path.
- [simdjson commit](https://github.com/simdjson/simdjson/commit/af2a43610e7c3560a24ab4016b186260dee748b8) — SIMD escape position finding; profile shares.
- [LaunchKit Herb benchmark](https://launchkit.codes/yield/rails-8-2-herb-erb-engine) — 207-template compile comparison.

_Not checked: no template parser prototype or benchmark was built; the main risk is Rails-safe-buffer and helper semantics differing from the native safety lattice._

---

## 31 — Shape-specialized JSON writers with folded Rails formatters

**Mechanism.**  
Generate a direct JSON-escaping writer per known fixed-shape object instead of calling a generic reflective encoder: emit literal field names, `append_decimal` for integers, and bulk-copy string fields through a compile-time escape classifier. Classify constant strings at compile time (no escapes → raw bytes; known escape bytes → pre-split literal chunks). For dynamic strings, scan with a 256-byte lookup table and escape only the rare bytes. Also fold deterministic Rails-style helpers — `number_with_delimiter`/`number_to_currency`/`number_with_precision` with constant options and `Time#utc.to_fs(:iso8601)` or literal `strftime` — into direct `append_decimal`/byte templates.

**Why hgb / novelty.**  
hgb has fixed class fields and no inheritance or reopening, so field shape is stable and serialization can be fully monomorphic. Existing `src/passes/text_fast.blood` and `src/emit/compiler_calls.blood:214-288` already optimize `to_s` decimal appends, interpolation and single-byte `gsub`, but neither understands JSON escapes nor time/number formats. `src/emit/format.blood` only parses literal `printf` into `d/i/s` segments, `src/passes/fold.blood` folds only integer binary arithmetic, and `src/emit/numeric.blood:115-155` covers JSON parsing/size only. `@derive(std.Json)` feeds generic `std.json.encode` in `src/drive/rails.blood`, `bugs.blood`, `audit.blood` and `sarif.blood`; `host/rails/host.rb` bridges only scalar `i64`/bool arrays. `examples/apps/` has no…

**Implementation sketch.**  
- Add a shape pass after type/class inference that recognizes sealed object types and emits a specialized encoder alongside the generic fallback.
- Reuse `buffers.blood` primitives (`append_decimal`, `append_piece`, reserve sizing) and add an `append_json_string` using a constant 256-byte class table plus byte-class fast loop.
- In `format.blood` or a new literal-format pass, precompile `%`/strftime/number templates when all options and locale-dependent inputs are constant; otherwise leave Ruby dispatch untouched.
- Gate specialization on absence of custom `as_json`/`to_json`, optional/unknown fields, and dynamic format options; expose decisions via `--inspect --optimizations`.

**Prior art / evidence.**  
- .NET `System.Text.Json` source generation moves metadata collection from runtime to compile time and emits concrete serializers.
- jsoniter-scala and Kotlin KSP serializers replace reflection with type-specific generated codecs.
- Ruby PRs 11542/11508 and Spinel PR 14468 show `strftime` cost concentrated in buffer management and civil-date conversion.
- Rails `NumberHelper` and `Time::DATE_FORMATS` use option hashes and converter objects; hgb can constant-fold literal calls, but Rails HTML-safe JSON (`<`, `>`, `&` escaping) must be modeled deliberately. [inference]

**Risks and verification.**  
- Ruby JSON, `ActiveSupport::JSON` and `to_json` differ on HTML entity escaping, `/`, floats, invalid UTF-8 and key order; keep them distinct modes.
- Number rounding (half-up vs binary float), negative zero, locale separators and timezone must be checked against CRuby and Rails.
- Add CRuby differential fixtures for escapes, Unicode, nil, empty strings and boundary numbers; compare specialized versus generic encoder outputs and verify guards refuse custom serializers.

**Impact / effort.**  
Payoff: medium-high for report encoding and native JSON endpoints; high once strings/objects reach the Rails bridge. Confidence: medium-high for codegen correctness, medium for end-to-end speedup. Effort: medium-large.

**Open questions.**  
- Should formatter folding live in `host/rails/project.rb` build-time rewriting or in the Blood compiler pass?
- Which shape source is first: `@derive(std.Json)` structs or Rails response objects requiring expanded bridge types?

**Sources.**  
- https://learn.microsoft.com/en-us/dotnet/standard/serialization/system-text-json/source-generation-modes — source generators move metadata work to build time.
- https://github.com/plokhotnyuk/jsoniter-scala — macros generate type-specific JSON codecs.
- https://adjoe.io/company/engineer-blog/generating-code-with-kotlin-symbol-processing — KSP serializer generation replaces library reflection.
- https://github.com/rails/rails/blob/main/activesupport/lib/active_support/number_helper.rb — option-driven number formatting implementation.
- https://github.com/ruby/ruby/pull/11542 — merged `strftime` buffer-growth optimization.
- https://github.com/matz/spinel/pull/14468 — O(1) civil conversion for time formatting.

Skipped runtime benchmarking and did not inspect Rails internals beyond helper entry points; speedup and Rails escaping behavior remain to be measured.

---

## 32 — Static Rails boot graph: Zeitwerk closure, eager/lazy partition, and precomputed asset/route tables

**Mechanism.** At build time, parse the Rails app with Prism and an allowlisted set of Rails conventions to emit a fingerprinted **boot manifest**: a Zeitwerk path→constant map plus constant-reference edges, the minimal startup closure per entrypoint, an asset path→digest table, and a precompiled route match table for literal routes. Embed it in generated host C or Blood data. At runtime, use it to resolve deferred constants without filesystem scanning or inflection, skip provably irrelevant initializers, and avoid first-request route/asset compilation. Any dynamic root, unrecognized initializer, or fingerprint mismatch falls back to normal Rails loading.

**Why hgb / novelty.** hgb already has Prism extractors and static source analysis in `host/rails/extract.rb`, `workers.rb`, `project.rb`, plus build-time digest recording and startup injection in `host/rails/host.rb`; `flake.nix` pins the build Ruby/Prism. Existing optimization passes (`src/passes/`) are numeric, loop, and allocation optimizations; none address loading or boot metadata. `docs/plans/rails-verification.md` explicitly identifies deferred constant loading and initializer ordering as missing for Blood-only boot. Bootsnap caches parse results and load paths, and Rails lazily defers route drawing, but neither performs ahead-of-time convention resolution with a build-time validity guard.

**Implementation sketch.**
- Extend `host/rails/project.rb`/build preparation to walk literal `config.autoload_paths` and `eager_load_paths`, apply Zeitwerk inflection, and emit `{absolute constant => relative file}` plus `camelize` exceptions; reject dynamic paths.
- Index constant reads/writes, `autoload`, and `require` nodes to compute the startup closure for `config/environment.rb` versus `runner`/server entrypoints; default request-only constants to lazy, startup-reachable ones to eager, preserving explicit `config.eager_load_namespaces`. Fail closed on `const_get`, `const_missing`, and reflection.
- Only eliminate initializer bodies proven side-effect-free outside app configuration; never drop railtie hooks that register middleware, routes, or observers. Emit ordering and a boot-manifest checksum.
- Precompute asset SHA1 digests using Propshaft’s algorithm/version (or consume `.manifest.json`) and lower literal `routes.draw` into exact-match entries plus a Journey fallback; embed both tables alongside `Host#startup` data.
- Surface manifest inventory and skipped nodes through `verify`-style JSON/viewer output; compare against real Rails boot, `Propshaft::Assembly`, and `RouteSet`.

**Prior art / evidence.**
- Zeitwerk maps paths to constants by naming convention and stores path→Cref mappings; `eager_load_dir` recursively traverses roots. Rails 7.2 tightened autoload path handling. [observed]
- Rails PR #52353 defers route drawing until the first request or `url_helpers`; ActionPack added a static-path exact-match route table. [observed]
- Propshaft memoizes SHA1 digests per asset and generates `.manifest.json`; load paths and compilers are assembled at boot. [observed]
- Bootsnap exists because Ruby boot still spends time loading/parsing code; a warm-Bootsnap eager load was measured around 143 ms in a small app. [observed]
- [inference] A convention-based manifest plus fingerprints can eliminate most of that work for hgb’s constrained subset, and is required anyway for Blood-only `const_missing`.

**Risks and verification.** Semantic drift from initializer side effects, `on_load` hooks, engine routes, custom inflectors, asset compilers, and digest/version changes—guarded by source/config fingerprints and conservative fallback. Lazy/eager changes can alter load order and thread safety; differential-test boot with and without the manifest, generated route recognition, asset digests/headers, and concurrent first requests. Initializer elimination needs recorded boot effects rather than source inspection alone; treat unsafe cases as review, not proof.

**Impact / effort.** Payoff: lower boot and first-request latency; unblocks deferred constants in `--runtime blood`. Confidence: medium for maps/tables, low-medium for initializer elimination. Effort: 1–2 weeks for hybrid-host cache priming; multi-week for full Blood runtime integration.

**Open questions.** Should manifests be keyed per entrypoint, and how should arbitrary user entrypoints be invalidated? Which initializer effects can be safely proven from source versus requiring a recorded boot trace?

**Not checked:** did not execute Rails boot or measure local costs; quantitative payoff remains unverified.

**Sources:**
- [Rails Autoloading and Reloading Constants](https://guides.rubyonrails.org/autoloading_and_reloading_constants.html) — Zeitwerk conventions, autoload/eager-load paths, and reloading semantics.
- [Zeitwerk loader.rb](https://github.com/fxn/zeitwerk/blob/main/lib/zeitwerk/loader.rb) — concrete path→Cref mapping and eager-load traversal implementation.
- [Rails PR #52353: Defer route drawing](https://github.com/rails/rails/pull/52353) — route drawing postponed until first request or `url_helpers`.
- [ActionPack CHANGELOG](https://github.com/rails/rails/blob/main/actionpack/CHANGELOG.md) — exact-match static route table optimization.
- [Propshaft load_path.rb](https://github.com/rails/propshaft/blob/main/lib/propshaft/load_path.rb) — asset load-path, compiler, and digest integration.
- [Bootsnap](https://github.com/rails/bootsnap) — parse/load-path caching baseline that AOT boot metadata can supersede.

---

## 33 — Packed-Slab and Borrowed-String ABI for the Rails Native Bridge

**Mechanism.** Replace the per-call, per-element marshalling in `host/rails/host.rb` (`as_i64`, `RB_ALLOCV_N`, `LL2NUM` + `rb_ary_push`) and `host/rails/jvm_host.rb` (`long[]` + JNI `GetLongArrayElements`) with a reusable, schema-tagged slab owned by a `TypedData` object on CRuby or a direct `ByteBuffer` on JRuby. Emit a packed row descriptor (field offsets, widths, scalar/string kinds) from `native.json`/`service.h`, support borrowed UTF-8 slices for string inputs, and let one batched entry evaluate several adjacent region methods over the same slab.

**Why hgb / novelty.** `src/emit/batch.blood` and `host/rails/host.rb` already collapse per-row calls into one `hgbrows_*` crossing, so generic “call batching” is done. What remains is the boundary itself: every row is unpacked from Ruby arrays into fresh `int64` storage, `bool` columns are widened, strings are rejected (`src/emit/host.blood:10`), and JRuby heap arrays may be copied at the JNI boundary. No pass in `src/passes/` addresses this host marshalling layer.

**Implementation sketch.**
- Emit a versioned layout struct per method from `native_type`/`NativeMethod`: field offsets, `i64`/`bool`/`utf8` kinds, result column offset; validate layout ID against the host.
- CRuby: allocate a growable slab in a `TypedData` wrapper (per thread) with explicit `dmark`/`dcompact`; borrow input strings via `RSTRING_PTR`/`RSTRING_LEN` while holding the GVL and forbidding callbacks/GC in the native loop; write results into pre-sized `rb_str_new(0, cap)` buffers before `rb_str_set_len`.
- JRuby: allocate a direct `ByteBuffer` once per thread, pass `GetDirectBufferAddress`/capacity through JNI registration in `jvm_host.rb`, and pack using `getLong`/`putLong` or bulk copies instead of `GetLongArrayElements`.
- Add string parameters to `compile_service`/`emit_batch` as read-only borrowed `(ptr,len)` descriptors; reject mutation and escaping.
- Keep trap ordering (valid-prefix trap before later conversion error) and the existing scalar ABI untouched.

**Prior art / evidence.**
- Ruby’s `efficient_extensions` guide recommends sized/bulk APIs (`rb_ary_new_capa`, `rb_str_buf_new`, `rb_ary_store`) and warns that `RARRAY_AREF` has no bounds check and `RARRAY_PTR` permanently affects GC; current `host.rb` uses `RARRAY_AREF` in both scalar and batch paths.
- RocksDB’s JNI benchmarks show `byte[]` crossings require heap copies while direct `ByteBuffer` avoids them; `[inference]` this applies to the `long[]` batch path in `jvm_host.rb`.
- Rails at Scale’s FFI JIT work shows per-call FFI wrappers cost ~2.5× a C extension; hgb already avoids FFI by linking `service.a`, confirming the remaining win is conversion/copy work. `[inference]`
- Shared memory/mmap (`io-memory`, shmem ring buffers) only helps if native workers move to a separate process; today they are in-process, so direct buffers beat IPC here.

**Risks and verification.**
- Lifetime/GC correctness with borrowed pointers: must hold GVL, prevent compaction or use `RSTRING_PTR` only across non-allocating native code; releasing GVL (`rb_nogvl`) requires owned copies.
- String edge cases: embedded NUL, frozen/embedded strings, non-UTF-8 encodings, and encoding metadata on output.
- Verify by extending `test/external/rails_boot.rb` and `bench/harnesses/rails_batch.rb` with strings, wide rows, frozen rows, traps, and timing comparisons; differential-test CRuby/JRuby against Ruby scalar results.

**Impact / effort.** Payoff: high for string/wide-row services and repeated batches, moderate for pure 3-column `rails_batch.rb`. Confidence: medium. Effort: medium-high (type-system extension plus both C/JNI bridges).

**Open questions.** Is a read-only, bounded `str` type enough to justify native string support, or should strings remain out of scope? Should slabs be thread-local forever or reset after each request to avoid retained memory?

**Sources.**
- [Ruby efficient extensions guide](https://github.com/ruby/ruby/blob/master/doc/efficient_extensions.md) — bulk/sized APIs, `RARRAY_AREF`/`TypedData` GC guidance.
- [RocksDB Java JNI benchmarks](https://rocksdb.org/blog/2023/11/06/java-jni-benchmarks.html) — direct `ByteBuffer` avoids heap-array copy across JNI.
- [Tiny JITs for a Faster FFI](https://railsatscale.com/2025-02-12-tiny-jits-for-a-faster-ffi/) — FFI call overhead vs C extension; boundary marshalling dominates.
- [JRuby MemoryIO docs](https://jrubydocs.org/libraries/jruby/10.1.0.0/org/jruby/ext/ffi/MemoryIO.html) and [JNR FFI critical natives issue](https://github.com/jnr/jnr-ffi/issues/86) — native memory/direct buffer access and array-passing limits.
- [Socketry IO::Memory](https://socketry.github.io/io-memory/) — shared/mmap memory remains relevant only for cross-process workers.

Skipped: I did not run builds or benchmarks and did not inspect Blood’s parser-level support for `str` slices, so the string-ABI sketch is an inference from the existing `i64`/`bool` bridge. Risk: borrowed string pointers are unsafe if the native loop allocates, calls back into Ruby, or releases the GVL.

---

## 34 — Rails DSL/Macro Fact Extraction

**Mechanism.** Extract literal class-body macros into a shared, provenance-tagged fact table: associations (`has_many`/`has_one`/`belongs_to`), validations, callbacks with `:on`/`:if`/`:unless`, literal scopes, and `ActiveSupport::Concern` inclusions (`included do`/`class_methods`). Normalize options and join each fact to `db/schema.rb`, the concern graph, and the method table, then compute an effect summary: predicate-only, writes field X, aborts/raises, or unknown. The same canonical keys drive duplicate/collision detection and predicate fix-sets.

**Why hgb / novelty.** Blood already extracts fragments in `schema_mapping` (`src/verify/insert_witness.blood`) for `has_many`/`belongs_to`/`enum`/`table_name=`, `schema_validation` (`src/verify/insert_generators.blood`) for one `before_validation` concern hook, and job/queue checks in `host/rails/workers.rb`; Prism `host/rails/extract.rb` only handles enums. `docs/plans/rails-verification.md` explicitly excludes callbacks and validation failures, and `src/passes/` has no Rails model facts; consolidating a general fact table is adjacent, not duplicate work. Novelty: facts feed both proof invalidation (callbacks that abort/write) and scope fix-sets, rather than lint-only rules.

**Implementation sketch.**
- Add `src/verify/model_facts.blood` (or extend `src/verify/bugs.blood`'s `BugLinks`/`BugInput`) to emit `ModelFact { owner, kind, name, canonical_options, guard, body_digest, effect, file, line }`; merge `app/models/**` and concern modules, reusing schema and association structs.
- Put dynamic forms (`class_name` computed, splat options, non-literal scope lambdas, custom DSL wrappers) into a `dynamic` barrier instead of guessing; normalize symbol/string keys and sort keyword pairs.
- Detect duplicates via canonical key: repeated association/scope/validation on one owner, scope colliding with association or column, duplicate callback target+conditions, enum/scope collisions. Detect dead targets: callbacks/validations naming missing methods or schema columns, concern `included do` never included, conditions naming missing predicates.
- Feed `src/verify/lifecycle.blood`, `insert_witness.blood`, and `lookup_witness.blood`: callbacks that write the modeled field or abort downgrade proofs to UNKNOWN; literal scopes contribute fixed columns to `SchemaTuple.fixed`; validation `presence`/`uniqueness` never substitutes for a DB unique index.
- Emit facts in `RailsReport`/`BugReport` JSON and `viewer/`; optionally supply enum/association types to `host/rails` native-service binding, not general `src/passes`.

**Prior art / evidence.**
- Rails' callback guide documents symbol/block/proc/object registration, `:on`, `:if`, `:unless`, ordering, and halting, so a save-phase summary must model guards and aborts.
- RuboCop Rails implements AST checks such as `HasManyOrHasOneDependent` and `ActiveRecordCallbacksOrder`; these are style/safety lint without a cross-pass fact IR `[inference]`.
- ICSE 2017 symbolic-model extraction reports that extracting formal models is usually manual/ad hoc due to dynamic features.
- ASE 2009 "Static Typing for Ruby on Rails" treats `validates_uniqueness_of` and generated AR model methods as typed constraints `[inference from abstract]`.

**Risks and verification.** Non-literal macros, concern reopening, `prepend`, `method_missing`, and custom DSL wrappers must shadow facts; unused associations/validations may be dynamically reached and only merit REVIEW. Callbacks can be skipped (`update_columns`, `save(validate: false)`), and transaction/association callbacks change ordering, so assumptions must stay in traces. Not checked: upstream Rails reflection diff on Chatwoot/Fizzy; a dynamic barrier may over- or under-approximate callback effects.

**Impact / effort.**
- Payoff: extends Rails verification past enums, catches dead/duplicate macros, and strengthens insert/lookup and scope-aware query analysis.
- Confidence: medium-high for extraction/lint; medium for proof tightening.
- Effort: medium—Blood-side parser plus schema/concern join; no runtime dependency.

**Open questions.**
- Should the extractor be Blood-native for `--runtime blood`, or Prism-first with a shared JSON schema?
- For unknown helper calls, use blanket UNKNOWN for affected proofs or taint only fields with syntactic writes?

**Sources.**
- [Active Record Callbacks](https://guides.rubyonrails.org/active_record_callbacks.html) — defines macro registration, conditional options, and abort/ordering semantics.
- [RuboCop Rails cops](https://docs.rubocop.org/rubocop-rails/latest/cops_rails.html) — AST checks for callback order and association options; style-level, no fact export.
- [Static Typing for Ruby on Rails (ASE 2009)](https://doi.org/10.1109/ase.2009.80) — models AR validations and generated model methods as static constraints.
- [Symbolic Model Extraction for Web Application (ICSE 2017)](https://sites.cs.ucsb.edu/~bultan/publications/icse17.pdf) — documents ad hoc/manual model extraction as a verification bottleneck.
- [Static Analysis for Ruby in the Presence of Gradual Typing](https://digitalcommons.dartmouth.edu/senior_theses/72/) — treats Ruby metaprogramming/eval as a primary analysis barrier.

---

## 35 — Interned atoms with flat operand spans for hgb's front end
**Mechanism.** Store identifiers and decoded string literals as 32-bit entries in a program-owned interner: one byte arena plus a view-keyed hash index. Store child lists for `Expr` nodes in a shared `Program.edges` arena addressed by `(start, len)` spans. Parser symbol tables key by symbol ID, and lexical scopes roll back an undo log instead of cloning the environment. The emitter resolves symbols once and caches escaped text; emitted runtime values remain independent.

**Why hgb / novelty.** Observed: `Token` already uses source spans (`src/syntax/lexer.blood:19-26`), but the parser repeatedly clones slices and keys maps by `str` (`src/syntax/parser.blood:66-84`, `parser_statement.blood:215-224`). `Expr` owns `str` fields and per-node `Vec<u64>` children (`parser.blood:5-18`), while checks, passes, and emission rescan text (`src/passes/regions.blood:89-94`, `src/emit/hash.blood:20-25`, `compiler_expr.blood:251`). Existing passes—including `arena`—optimize generated Ruby programs at runtime, not compiler storage. `src/drive/native_cache.blood` hashes emitted code only after parsing, checking, and emission, so compiler work remains cached-out only at the native-build stage.

**Implementation sketch.**
- Add `Symbols { bytes, spans, index }`; pre-intern identifier tokens and decoded literals, replacing `str` in parser maps and `Expr::Send`/`Builtin`/`Text` with `Sym`.
- Replace `Vec<u64>` expression children with `Span` into `Program.edges`; put template segments and bindings in separate arenas. Keep node IDs distinct because types and effects are keyed per evaluation site.
- Replace the three `p.locals.clone()` scope saves with checkpoint/undo entries that restore shadowed bindings; preserve `loop_locals` escape handling (`parser_statement.blood:229-247`).
- Cache `quoted_text` per symbol in the emitter and expose symbol lookup to check/emit passes without a runtime pass flag.
- Leave `native_cache` schema unchanged; stable symbols can later support per-function IR digests.

**Prior art / evidence.**
- GCC guarantees one `IDENTIFIER_NODE` per spelling, enabling pointer equality instead of `strcmp`.
- rustc's interner is bidirectional, assigns compact tags, and pre-interns common keywords.
- SML/NJ hash-consing reduced replication and improved equality/locality, but its authors note per-allocation table lookup can offset gains and therefore hash-cons only survivors.
- B2R2 reports that retrofitted hash-consing needs wrapper nodes and substantial engineering effort. `[inference]` Whole-AST hash-consing is unsafe here because node IDs are analysis sites (`src/check/infer.blood:28-34`); intern atoms, not nodes.
- LLVM's `SmallVector` warns that inline storage enlarges every object; `[inference]` a flat edge arena is safer than embedding vectors in every AST node.

**Risks and verification.** Interning must never share mutable Ruby string buffers; emitted literals must still create fresh runtime values. Template binding rewrites (`parser_statement.blood:198-208`) require mutable edge slots or excluding templates from the arena. Differential parse/check/emit tests should compare diagnostics, generated code, and runtime behavior with interning on/off; collision handling must compare bytes.

**Impact / effort.** Payoff: lower compile-time allocations and hashing; runtime output unchanged. Confidence: medium, unprofiled. Effort: medium-high, wide parser/emitter churn.

**Open questions.** What fraction of compile time is Blood-side parsing/checking versus `blood build`? Does Blood's `Map` support borrowed-`str` lookup and reversible scope edits cheaply?

**Sources.**
- [GCC Identifiers](https://gcc.gnu.org/onlinedocs/gccint/Identifiers.html) — unique identifier nodes make equality a pointer comparison.
- [rustc symbol interner](https://github.com/rust-lang/rust/blob/master/compiler/rustc_span/src/symbol.rs) — compact bidirectional symbol tags with pre-interned keywords.
- [Hash-Consing Garbage Collection](https://www.cs.princeton.edu/research/techreps/115) — replication/equality gains must outweigh interning costs.
- [B2R2](https://www.ndss-symposium.org/wp-content/uploads/bar2019_51_Jung_paper.pdf) — retrofitting hash-consed ASTs adds wrapper and engineering overhead.
- [LLVM Programmer's Manual](https://llvm.org/docs/ProgrammersManual.html#llvm-adt-smallvector-h) — inline small vectors trade object size for fewer allocations.

Skipped: no profiler measurement or prototype; compile-time payoff is inferred. Risk: wide AST representation churn.

---

## 36 — Isolated parallel compile units with deterministic joins
**Mechanism.** Add a bounded worker pool at two safe boundaries: parse/rewrite each `require_relative` file independently in `host/rails/project.rb`, then after the global type fixed point finishes, schedule independent function emission units in `src/emit/compiler.blood`. Workers return owned fragments/descriptors; the coordinator merges them in canonical file/function index order. `infer` remains serial because its whole-program fixed point and first-conflict diagnostics depend on visit order.

**Why hgb / novelty.** `host/rails/project.rb` parses files serially through Prism; `src/drive/project.blood` waits for one linked source; `generate` and `emitter_functions` (`src/emit/compiler.blood:458`, `src/emit/compiler_functions.blood:80`) append directly into one mutable `Emitter.out`. Nothing in `src/passes/` or `src/check/` schedules work concurrently. Blood’s worker model matters: `src/check/threads.blood` and the emitted `std.tasks.for_n_bounded` in `src/emit/compiler_analysis.blood:57` clone pools and return only scalars, strings, or fresh integer arrays; parallel emission therefore needs immutable inputs and per-worker output buffers, not shared `Emitter` mutation. `src/drive/native_cache.blood` hashes the exact generated Blood, so schedule-depe…

**Implementation sketch.**
- Frontend: speculative parse of files as `require_relative` directives are discovered; workers return source edits/declaration summaries; link and number files in original traversal order.
- Compiler: finish `infer`, `check_threads`, and global scans serially; build function units and dependencies, then run `std.tasks.for_n_bounded` or a process pool over ready units.
- Emitter: freeze `Program`, `types`, and pass decisions; each worker gets its own `Emitter` fragment and `Passes`; join fragments by function index, then emit prefix/suffix and sort diagnostics by node/source position.
- Add `--jobs N` / `HGB_JOBS`, with `N=1` byte-identical fallback and automatic serial mode for small inputs.
- Keep `src/profile/profile_build.blood` serial initially; its temporary package and worker-source emission can reuse the same unit interface later.

**Prior art / evidence.**
- A work-stealing parallel query system for a Go frontend reported a 10× compile-time reduction and 5× incremental improvement, relying on recorded dependencies and immutable query results.
- rustc parallelizes codegen units by default and type/borrow/MIR work with `-Z threads`; even so, a 2025 PR had to make query-cycle breaking deterministic, showing parallel sched-
uling can change diagnostics.
- ThinLTO merges compact summaries serially, then runs module backends in parallel with incremental caching — the closest analogue to hgb’s serial fixed point plus parallel function units.
- `[inference]` Prism thread safety under Ruby’s GVL, and whether Blood `std.tasks` can share read-only compiler structures without expensive cloning, need measurement before choosing tasks versus processes.

**Risks and verification.**
- Determinism: assert identical emitted Blood bytes for jobs=1 versus jobs=8 across `test/` and `test/external/`; include `--diff` runs and cache-key stability.
- Blood isolation: workers must not mutate shared pools or perform I/O; guard with a serial fallback if capture constraints fail.
- Performance: parallel parse/emit may be dwarfed by `blood build --lto full`; measure phase timings on large project inputs first.

**Impact / effort.** Expected payoff: high on large multi-file projects, low on small benchmarks. Confidence: medium for frontend parsing, lower for Blood-native task sharing. Effort: medium for frontend workers, high for safe unitized codegen.

**Open questions.**
- Does Blood 0.0.28 allow read-only shared captures in tasks, or must each unit re-parse/deserialize its slice?
- What fraction of project compile time is frontend/link versus Blood LTO build?

**Sources.**
- [Parallel Query Systems: Demand-Driven Incremental Compilers](https://www.diva-portal.org/smash/get/diva2:1783240/FULLTEXT01.pdf) — work-stealing parallel query execution and dependency tracking.
- [rustc-dev-guide: Parallel compilation](https://github.com/rust-lang/rustc-dev-guide/blob/main/src/parallel-rustc.md) — parallel codegen units and query-system constraints.
- [rust-lang/rust#149849: Deterministic query cycles for parallel front-end](https://github.com/rust-lang/rust/pull/149849) — why parallel query scheduling needs deterministic conflict resolution.
- [Clang ThinLTO](https://clang.llvm.org/docs/ThinLTO.html) — summary/index phase followed by parallel backends and incremental cache.

*Skipped: running any compiler checks; the proposal is based on static inspection and external documentation. Risk: Blood task-capture semantics and actual compile-time phase costs remain unverified.*

---

## 37 — Split-phase content-addressed cache with semantic dependency manifests
**Mechanism.** Cache four pipeline actions separately: project linking, checking/proof generation, Blood emission, and native/Blood artifact creation. Key every entry by BLAKE3 over phase name, compiler build fingerprint, options, input content hashes, and a manifest of content hashes actually read. Storing both output and dependency manifest enables early cutoff: when an upstream action reruns but produces identical bytes, downstream entries remain valid.

**Why hgb / novelty.** `src/drive/native_cache.blood` caches only emitted Blood source to executable, using a 4096-slot direct-mapped store and a 1 MiB artifact limit. `src/main.blood` invokes it only for plain compilation; `src/drive/targets.blood` and `src/profile/profile_build.blood` rebuild uncached. `src/drive/project.blood` runs the external Ruby/Prism linker (`host/rails/project.rb`) before any cache lookup, so edits to `require_relative` includes or entry constants rerun linking even when other outputs are unchanged. Analysis consumers (`tools/web/main.blood`, `viewer/main.blood`) also have no persistent result cache; `site/blood-worker.js` memoizes only the compiled WASM module.

**Implementation sketch.** 
- Add an immutable manifest store: full digest paths (`xx/<digest>`), atomic writes, phase/input/output/dependency digests; retain existing no-hardlink and feature-disable guards.
- Link cache manifest records canonical source paths and digests from `@loaded`, directive options, and constant initializer slices without evaluating constants; unchanged digests skip Ruby extraction.
- Share portable, semantic phase results (diagnostics, proof spans, fold/type facts) across CLI, viewer WASM, and web by hashing linked source + hgb/build options. Per-method pass summaries keyed by normalized body + inferred-signature digest can reuse unchanged methods.
- Keep executable artifacts platform-scoped: emitted Blood + flags + resolved Blood/clang identities, as `native_cache.blood` currently does; add target/profile keys only after verifying output/header/manifest consistency.
- Viewer/web keep bounded LRU caches for repeated sample and `hgb.inspect` calls; have hashes portable while artifacts stay local.

**Prior art / evidence.** 
- Bazel separates Content-Addressable Storage from action-cache entries, keying actions by explicit inputs, command line, and environment.
- Rust's incremental query evaluator persists per-node key fingerprints and verifies loaded values before reuse.
- CGO 2024 describes a stateful compiler retaining prior analysis summaries to accelerate edited files.
- `[inference]` Skipping the Ruby/Prism extraction step likely dominates repeated project checks; method-level reuse may give smaller gains.

**Risks and verification.** 
- Constants are not evaluated by `host/rails/project.rb`; hashing initializer source must include every referenced constant/directive transitively, or fall back to full linking.
- Corrupt, stale, or option-mismatched manifests must miss safely; compiler build ID and `HGB_RUNTIME_SRC` allowlist changes must invalidate analysis/profile entries.
- Differential checks: compare cached/uncached diagnostics, proof JSON, emitted Blood, and executable outputs across edited includes, constants, and environment overrides.

**Impact / effort.** Payoff: high for repeated checks and profile rebuilds, moderate for full native builds. Confidence: medium `[inference]`. Effort: medium-large.
**Open questions.** Should stores be per-workspace or user-global for CI reuse? Which `hgb` build identity must participate when runtime sources change?

**Sources.**
- [Bazel Remote Caching](https://bazel.build/remote/caching) — actions are keyed by declared inputs, command line, and environment variables.
- [Bazel Remote Execution API](https://github.com/bazelbuild/remote-apis/blob/main/build/bazel/remote/execution/v2/remote_execution.proto) — separates action cache results from content-addressable storage.
- [Rust Incremental Compilation in Detail](https://rustc-dev-guide.rust-lang.org/queries/incremental-compilation-in-detail.html) — query dep-graph evaluation with fingerprints and cached values.
- [Enabling Fine-Grained Incremental Builds by Making Compiler Stateful (CGO 2024)](https://dl.acm.org/doi/10.1109/CGO57630.2024.10444865) — retaining compiler analysis state across edited inputs.

---

## 38 — Lexer/parser optimization and Prism integration

**Mechanism.** Add a content-addressed “parse capsule” layer shared by project/audit modes: cache per-file Prism extraction artifacts in `host/rails/` and per-file hgb token streams/`AuditFile` results in `src/drive/`, keyed by BLAKE3(source bytes + Prism/hgb version + options). On warm runs, only changed files are reparsed; the linker reassembles cached units as ordered source segments and rebases token offsets instead of concatenating and re-lexing the whole project. Inside the lexer, keep tokens offset-only and add a word-at-a-time ASCII fast path plus lexer-level keyword Kinds/interned symbol IDs.

**Why hgb / novelty.** `host/rails/project.rb:59` runs `Prism.parse_file` on every file and `src/drive/project.blood:63` then runs hgb’s Blood parser over the linked source; `src/drive/audit.blood:43` clones and reparses every file independently. `src/drive/native_cache.blood:8` only caches the final native executable after Prism, lexing, parsing, inference and emit have already run. No pass reuses lexer/parser work; `src/syntax/lexer.blood:84` scans bytes scalar and `src/syntax/parser.blood:604` re-slices/compares `"class"`, `"module"`, `"require"` strings. Existing passes are optimization/codegen passes, not frontend memoization.

**Implementation sketch.**
- Cache Prism extraction units (declarations, methods, comments, edits, `require_relative` edges) in Ruby; include Prism gem/Ruby version and options in the key, not just file hash.
- Cache hgb lexer token vectors for audit/project fragments; store source spans relative to each file, then rebase when linking. Make `audit_source` accept borrowed source or segments to remove `source.clone()`.
- Represent linked source as `Vec<Segment>` (original text + edit overlays) with a span-to-file/line map; parser diagnostics use it directly.
- Extend `Kind` with `Class`, `Module`, `Self`, `Require`, `DefineMethod` (or a symbol table) so the lexer classifies once; parser maps keyed by interned IDs.
- Add SWAR 8-byte identifier/whitespace/comment scanning with scalar fallback for non-ASCII and tails; reuse the same scanner in `src/syntax/bug_lexer.blood` if shared helpers fit.

**Prior art / evidence.**
- Prism PR #4006 reports ~22% parser speedup from SIMD/SWAR `strpbrk`, ASCII identifier scans, local-scope bloom filters, arena metadata, and wyhash constant pools.
- Prism’s ASCII identifier fast path (ruby/ruby `81f6ec4`) uses NEON/SSE2/WASM/SWAR with byte-at-a-time fallback; suitable template for Blood’s scalar loop.
- Prism’s C API documents `pm_serialize_parse`, showing AST serialization is supported; `[inference]` Ruby Prism API has no incremental reparse entry point, so per-file capsule caching is the practical reuse boundary.
- Certified-split-point work shows parallel lexing needs language-specific safety certificates; `[inference]` independent project files already provide safe split boundaries without one.

**Risks and verification.**
- Cache invalidation and security: include analyzer version, Prism/Ruby version, options, and env/toolchain inputs; use atomic writes, content tags, and no symlink following like `native_cache.blood`.
- Semantic edge cases: UTF-8 identifiers, heredocs, interpolation, CRLF, syntax errors, and rewritten edits must produce identical diagnostics/offsets. Differential-test cached vs fresh runs over a corpus.
- SWAR must guard endianness/non-ASCII and fall back; test tail lengths 0–15 and compare token streams.

**Impact / effort.** High on repeated project/audit/check runs (warm path avoids double parse and re-lex); medium on cold single-file parses. Confidence medium. Effort medium for capsule/segmented source, small for keyword Kinds/SWAR.

**Open questions.**
- Can Blood expose unaligned `u64` loads or a `Bytes` view cheaply enough for SWAR, including WASM/native targets?
- Should cached Prism artifacts live in the user cache dir or a project-local `.hgb` directory given trust and cleanup constraints?

**Sources.**
- [Prism #4006 — Optimizations](https://github.com/ruby/prism/pull/4006): ~22% parser speedup from SIMD/SWAR, bloom filters, arenas, wyhash.
- [ruby/ruby 81f6ec4 — Fast-paths for ASCII-only identifiers](https://github.com/ruby/ruby/commit/81f6ec4e2c33fbbdd1224eda47f41b661497c8cc): NEON/SSE2/WASM/SWAR scanner with scalar fallback.
- [Prism C API](https://ruby.github.io/prism/c/index.html): parse/serialize API and arena lifecycle.
- [Certified Split Points for Parallel Lexing](https://arxiv.org/abs/2608.03473): split-symbol conditions and parallel lexing limits.

---

## 39 — Trap-aware SCCP, GVN, DSE and emitter peepholes

**Mechanism.** Add a late simplification layer over hgb’s typed structured IR: structured-CFG SCCP, trap-aware GVN/CSE, liveness-driven DSE, and destination-directed temporary cleanup. Hgb’s `Program` is a flat statement list plus expression DAG IDs, mutable slots and explicit checked traps; each rule therefore needs a pure-and-total proof and an effect/version guard.

**Why hgb / novelty.** `fold.blood` handles only literal operands before inference; `optimize.blood` tracks one array guard/store; `liveness.blood` deletes only dead `Float` locals; `scalar.blood` inlines single-use scalar trees and rejects wide/guarded sites. No generic dominance, value numbering, CFG constant lattice or liveness analysis exists. Unreachable Ruby arms still type-check (`test/optimizations/inline.rb`), so SCCP must run after `program_types`, unlike `fold`, and cannot hide errors; LLVM/GCC UB-based rules are unusable. The unexplored direction is a shared checked-IR dataflow layer feeding existing specialized passes, not another loop pattern.

**Implementation sketch.**
- Add `src/passes/simplify.blood` after `program_types` in `check_program`; recover blocks from `If/Else/EndIf`, `While/EndLoop`, `Break/Next`, with slot versions from `Bind/Store`.
- SCCP uses undefined/constant/overdefined plus reachable edges, iterates loop headers to fixpoint, folds proven tests and feeds `bounds`, `reserve`, `unroll`; suppress unreachable emission only after all diagnostics.
- GVN hashes `(op, type, canonical operands, slot version)`; require pure-total nodes and dominating execution; reuse a slot or one temporary, never hoist a checked operation. DSE walks backward liveness with call/write/alias kills, deleting only overwritten saves and pure-total dead binds.
- Emit safe non-scalar `Bind`s directly into `v$id` instead of `let t$id=…; let v$id=t$id`; coalesce non-reassigned copies structurally. Report via `choose_pass`/`--inspect --optimizations`, preserve node IDs and spans for `viewer/graph.blood`, and add a `simplify` `PassOptions` flag.

**Prior art / evidence.**
- `[sourced]` Wegman/Zadeck define SCCP as constant propagation plus unreachable-branch discovery; LLVM notes SCCP makes definitions dead, recommending DCE afterward.
- `[sourced]` GCC ships `-ftree-ccp`, `-ftree-copy-prop`, `-fgcse`, `-ftree-dse` (“overwritten … without intervening loads”) and `-fpeephole2`; these are baseline hgb omissions.
- `[sourced]` LLVM GVN hashes opcode/type/operands and consults dominators/MemorySSA. `[observed]` `docs/performance.md` shows local emission cut `let tN` from 237 to 147, leaving non-scalar/wide/guarded copies; timing deltas were not isolated.

**Risks and verification.** Checked arithmetic, indexing, div/mod and conversions can trap; only delete or hoist after proving totality or prior must-execution. Calls, writes, unknown aliases, globals, output and loop backedges kill facts; only nil/false are falsy. Use conservative overdefined states, node/iteration caps and existing fallbacks. Verify with `--diff` across `--passes none|simplify|all`, `--limit` and `--bisect`, running `test/run.sh --group optimizations` plus the 75-program corpus. Because `--diff` requires successful exits, compare compiled binaries’ exit status and stderr for traps as `test/scripts/optimizations.sh` does; cover `if false` type failure, call aliasing, overflow order and loop `next`/`break`. `--semantic-diff` itself says it d…

**Impact / effort.**
- **Payoff:** `[inference]` medium for code size/compile time and enabling specialized passes; raw speed likely small because Blood `--opt 3 --lto full` already sees emitted code.
- **Confidence:** high for trap/effect guards and copy removal; medium for measurable runtime.
- **Effort:** M–L for SCCP+GVN; S–M for DSE plus destination-directed peephole.

**Open questions.**
- Intraprocedural only, or whole-program call-graph SCCP for constant arguments? Specialization risks code growth and exported entry points.
- Measure surviving temporaries and machine code before choosing GVN scope; `verify/paths` may offer bounded witnesses for SCCP edges.

**Sources.**
- [Wegman & Zadeck, *Constant Propagation with Conditional Branches*](https://rsim.cs.illinois.edu/arch/qual_papers/compilers/wegman91.pdf) — SCCP combines sparse constant propagation with conditional-edge reachability.
- [GCC Optimize Options](https://gcc.gnu.org/onlinedocs/gcc/Optimize-Options.html) — documents `-ftree-ccp`, `-ftree-copy-prop`, `-fgcse`, `-ftree-dse`, and `-fpeephole2`.
- [LLVM Analysis and Transform Passes](https://llvm.org/docs/Passes.html#gvn-global-value-numbering) — GVN, basic-block-local DSE, and SCCP that leaves dead definitions.
- [LLVM `GVN.cpp`](https://github.com/llvm/llvm-project/blob/main/llvm/lib/Transforms/Scalar/GVN.cpp) — hash-keyed expressions with dominator and memory-dependence queries.
- [Alive2](https://github.com/AliveToolkit/alive2) — SMT translation validation for LLVM refinements; a future model beyond differential testing.

---

## 40 — Content-addressed, profile-aware build graph for native executables

**Mechanism.** hgb always builds generated Blood with `--release --opt 3 --lto full` in a fresh temporary package and `--db` store, then caches only the completed executable (`src/main.blood:3-42`; `src/drive/native_cache.blood:8-58`). Distinct programs therefore lose Blood’s per-workspace reuse, and PGO builds disable the cache (`native_cache.blood:27`). Proposal: cache the build graph by content—emitted Blood → Blood object/std cache → optional profile → linked/post-optimized binary—with every edge keyed by flags, profile, and tool versions.

**Why hgb / novelty.** hgb already emits one whole-program package with full LTO, so more whole-program visibility adds little; the unexploited layer is build orchestration and layout—no hgb code or `flake.nix` requests ICF, section GC, stripping, PGO, or BOLT, and only browser WASM gets `wasm-opt -Oz`. Existing `src/passes/` are numeric/loop rewrites rather than link/layout policy, while hgb’s exact call graph and trap paths enable static cold-path outlining without BOLT.

**Implementation sketch.**
- Extend `build` with optional `--build-cache`/`--pgo-profile`; keep defaults. Key entries by generated Blood, flags, target, `blood`/Clang/linker identity, and profile digest.
- Use Blood’s `--pgo use=merged.profdata`, `--lto full|thin`, and `--opt 3`; require an explicit instrumented `--pgo generate` run—never execute user code during compilation.
- Test ELF `--gc-sections`/`--icf=safe`, Mach-O `-dead_strip`, and LLVM `-enable-merge-functions` only for closed executables, preserving `cdylib` exports. Keep BOLT opt-in: Linux ELF only, with `--emit-relocs` and a perf/instrumentation profile.
- Outline repeated trap/output-flush sequences from `src/emit/output.blood` into shared `@cold` Blood helpers so entry and hot loops stay contiguous.

**Prior art / evidence.**
- BOLT reorders blocks/functions using perf or instrumentation, but targets only X86-64/AArch64 ELF with symbols and ideally `--emit-relocs`/`--no-relax`; macOS is unsupported.
- Clang PGO requires representative profiles (generate, run, `llvm-profdata merge`, use); unexercised code is treated as cold.
- LLVM MergeFunctions folds structurally equal IR, not Ruby-level equivalents, and may retain thunks when addresses are observable.
- LLD supports LTO and `-icf=all`; Blood documents `--lto thin`, `--pgo generate/use`, `@cold`, and `objs`/`thinlto` caches. `[inference]` hgb’s temporary `--db` defeats per-workspace reuse; global object-cache behavior is unverified.

**Risks and verification.**
- ICF/folding can break function identity, backtraces, FFI/JNI, and exports; restrict to closed executables and exclude `cdylib` boundaries.
- Profiles are workload- and platform-specific; stale profiles must fall back cleanly. Verify identical stdout/stderr/exit/trap behavior, binary bytes, cold-build time, and 15-run launch medians.
- The 148.3 KiB median unstripped executable leaves limited size upside; prioritize cache reuse before BOLT/PGO.

**Impact / effort.**
Payoff: high compile-time reuse, modest size/startup gains.  
Confidence: medium for caching, low–medium for PGO/BOLT at millisecond launches.  
Effort: medium for cache/flags, high for BOLT integration.

**Open questions.**
- Can Blood pass linker options and share object/std artifacts across isolated workspaces without weakening cache invariants?
- Do safe ICF and MergeFunctions preserve trap semantics and exported symbols on Linux/macOS? Not checked: no builds or binary measurements were run.

**Sources.**
- [LLVM BOLT README](https://raw.githubusercontent.com/llvm/llvm-project/main/bolt/README.md) — ELF-only post-link layout; requires symbols, relocations, and representative profiles.
- [Clang PGO manual](https://clang.llvm.org/docs/UsersManual.html#profile-guided-optimization) — two-phase instrumentation/profile-use workflow and stale-profile caveats.
- [LLVM MergeFunctions](https://raw.githubusercontent.com/llvm/llvm-project/main/llvm/lib/Transforms/IPO/MergeFunctions.cpp) — structural IR folding and address-observability limits.
- [LLD documentation](https://lld.llvm.org/) — LTO and ICF support.
- [Blood performance guide](https://raw.githubusercontent.com/anomalyco/blood/v0.0.28/docs/guide/perf.md) — `--lto`, `--pgo`, `@cold`, and cache controls.
- [Blood compiler workflow](https://raw.githubusercontent.com/anomalyco/blood/v0.0.28/docs/compiler-workflow.md) — cache layout and `--db` behavior. Web search providers were rate-limited; primary docs were fetched directly.

---

## 41 — JSPI stack switching with one shared streamed Module

**Mechanism.** Replace Binaryen Asyncify with JSPI: wrap `_start` in `WebAssembly.promising` and WASI `fd_read` in `WebAssembly.Suspending`; when input is empty, `fd_read` returns a Promise resolved by the next worker message. Compile `browser.wasm` once with `compileStreaming`, then send the stateless `WebAssembly.Module` to the hirb, proof and visibility workers, each instantiating its own memory.

**Why hgb / novelty.** `flake.nix:143-150` builds `tools/web/main.blood` as `wasm32-wasip1`, Asyncify-instruments `fd_read`, then runs `-Oz`; `site/blood-worker.js` manually unwinds/rewinds and allocates an extra stack page, while every `site/lab.js` worker independently compiles the module (`lab.js:21`, `blood-worker.js:56`). `src/drive/targets.blood` and native `viewer/` are off this path. Since hgb emits Blood, not Wasm, WasmGC/tail calls need backend work and `--enable-simd` only permits vectors; `src/passes` cannot remove Asyncify or duplicate compilation. Module sharing, not parallel threads, is the applicable Worker optimization for this serial checker.

**Implementation sketch.**
- Remove Asyncify passes from `web-demo`; retain `_start`, `-Oz`/coalescing, and SIMD only if Blood actually emits vectors.
- In `blood-worker.js`, replace Asyncify state with a pending input resolver: `fd_read` returns its Promise only when hirb needs another line, flushing output first.
- Instantiate with `new WebAssembly.Suspending(fd_read)`; call `WebAssembly.promising(api._start)`. Reuse one hirb instance; recreate proof instances after traps.
- Compile once in `lab.js`; `postMessage` the Module to workers. Feature-detect JSPI, retaining Asyncify as fallback until Safari ships it.
- Derive worker and wasm query versions from one build digest instead of manual `?v=7`.

**Prior art / evidence.**
- Emscripten: Asyncify can make Wasm “much larger”; JSPI leaves code size unchanged.
- V8: JSPI is phase 4, available in Chrome 137/Firefox 139, with essentially constant-time suspension/resumption.
- MDN: `WebAssembly.Module` is stateless, efficiently shared with Workers and instantiated repeatedly.
- Wizer: 1.35×–6× initialization gains, but warns data sections can grow; pre-initialization is a poor first trade here [inference].
- V8: realistic WasmGC/deoptimization gains are 1–8%, relying on GC types/`call_ref` absent from hgb’s path.

**Risks and verification.**
- JSPI permits suspension only across Wasm frames; verify `_start` reaches `fd_read` without JS→Wasm re-entry [inference].
- Preserve prompt ordering and byte-identical reports; timeouts must discard, never replay, a suspended instance.
- Measure module bytes, first-load compile, per-edit time and memory. Safari support and hgb savings remain unverified.

**Impact / effort.** Smaller, non-instrumented module plus one compile shared by all workers; no compiler-loop speedup. Confidence medium [inference]; effort medium (JS, Nix, browser compatibility).

**Open questions.**
- Is a dual JSPI/Asyncify artifact acceptable, or should unsupported browsers fail explicitly?
- Can Blood export a dedicated suspending stdio entry point to avoid unrelated imports risking stack constraints?

**Sources.**
- [Introducing the WebAssembly JavaScript Promise Integration API](https://v8.dev/blog/jspi) — phase 4; Chrome 137/Firefox 139; essentially constant-time suspension.
- [Emscripten: Asynchronous Code](https://emscripten.org/docs/porting/asyncify.html) — Asyncify can greatly expand Wasm; JSPI retains code size.
- [MDN: WebAssembly.Module](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/WebAssembly/Module) — compiled modules share efficiently with Workers.
- [V8: Speculative Optimizations for WebAssembly](https://v8.dev/blog/wasm-speculative-optimizations) — WasmGC gains depend on GC types/`call_ref`; realistic speedups 1–8%.
- [Wizer](https://github.com/bytecodealliance/wizer) — 1.35×–6× initialization gains, with data-section growth caveat.

---

## 42 — Borrowed-view ABI and host-op specialization

**Mechanism.** Extend the Rails bridge from scalar words to length-delimited `HgbView { ptr, len, flags }` values for `Text` and `Buffer`. The host borrows Ruby/JVM bytes, keeps owners live, and calls a certified leaf Blood method synchronously; output fills caller storage. A host-op table (clock, write, file snapshot, env) then invokes direct C functions rather than Ruby dispatch.

**Why hgb / novelty.** `src/emit/host.blood:8-50`, `host/rails/host.rb:55-130`, `jvm_host.rb:36-100`, and `src/drive/targets.blood:35-65` accept only `i64`/`bool`; `src/emit/batch.blood:71-88` packs rows into an `int64` array and the host boxes results per row. Existing passes optimize in-process strings and arrays (`text_fast`, `arena`, `output`), not cross-runtime representation. hgb's closed-world types plus `needs`/`fails` purity checks can prove a method never calls Ruby or retains a view—something general FFI cannot.

**Implementation sketch.**
- Add text/buffer kinds to `NativeMethod` and `TargetManifest`; emit naturally aligned 24-byte views and SoA column descriptors with `_Static_assert`s, not packed structs.
- CRuby borrows via `RSTRING_GETMEM`, roots `VALUE`s on the C stack, and forbids Ruby callbacks/GC during the call; releasing the GVL requires Ruby's safe copy.
- JNI uses direct `ByteBuffer` for buffers; Java `String` pays one UTF-16→UTF-8 copy as fallback.
- Batch columns use pointer/length arrays and one output builder. Direct host ops (`write_out`, `Clock.now`, read-only `File.read`, `ENV`) reuse `src/emit/output.blood`'s view writer, only for leaf methods.

**Prior art / evidence.**
- Arrow C Data Interface uses small C structs plus a release callback for zero-copy sharing without an adaptation layer.
- LuaJIT FFI passes `const char[]` without copying (unlike `char[]`); its buffers expose `ref` and `reserve`/`commit`, noting non-NUL termination.
- Python's buffer protocol/PEP 3118 requires release because exporters can reallocate; Ruby's `rb_str_no_gvl_safe_acquire` copies because compaction can mprotect embedded strings. [Observed]
- Existing Rails batches drop 1,024-row dispatch from 43.625 µs scalar to 5.375 µs batch. [Observed]

**Risks and verification.**
- Views can go stale through mutation, compaction, aliasing, or retention. Require no Ruby call/GC while borrowed; copy on non-leaf paths, traps, writable/retained views, and GVL release.
- Guard encoding, embedded NUL, length overflow, and flags; differential-test against CRuby/JRuby, run ASan/UBSan/TSan, and measure dispatch/copies separately from request time (`bench/harnesses/rails_batch.rb`).

**Impact / effort.**
Payoff: [INFERENCE] removes string copies and per-row marshalling; large on short-string columns, modest end-to-end.
Confidence: high for CRuby/ABI safety, medium for JVM zero-copy.
Effort: ~3-5 days compiler/host contract plus per-runtime wrappers; read-only slices alone ~2 days.

**Open questions.**
- Can Blood accept borrowed `[u8]`/`str` without importing its runtime?
- Is GVL-free execution required, forcing copies for all strings?

**Sources.**
- [Arrow C Data Interface](https://arrow.apache.org/docs/format/CDataInterface.html) — minimal C structs and release callback; zero-copy by design.
- [LuaJIT FFI Semantics](https://luajit.org/ext_ffi_semantics.html) and [String Buffer](https://luajit.org/ext_buffer.html) — borrowed `const char[]`, `ref`, `reserve`/`commit`, non-NUL caveat.
- [Python Buffer Protocol](https://docs.python.org/3/c-api/buffer.html) and [PEP 3118](https://peps.python.org/pep-3118/) — pointer/length/readonly views and mandatory release.
- [Ruby `rstring.h`](https://raw.githubusercontent.com/ruby/ruby/master/include/ruby/internal/core/rstring.h) and [`string.h`](https://raw.githubusercontent.com/ruby/ruby/master/include/ruby/internal/intern/string.h) — `RSTRING_PTR`/`GETMEM`; no-GVL compaction copy.
- [JNI Functions](https://docs.oracle.com/en/java/javase/21/docs/specs/jni/functions.html) — string/array access and release semantics.

_Skipped: web_search (providers returned 429/403); primary docs fetched directly. Risk: borrowed-slice support in Blood is unverified._

---

## 43 — Startup and runtime initialization optimization
**Mechanism.** hgb materializes every literal array constant as mutable runtime state: `main` pushes each `p.array_constants` entry via `array_dense(std.json.encode(...))` and passes `arrays` to every function, even when the constant is dead or read-only. Emit proven read-only integer constants as Blood `priv const [i64; N]` rodata tables (the pattern already used by `affine_tables` and `SERIES_$index`), keeping `RArray` only when a value can escape or mutate. On the interpreter path, replace eager `ruby_install_core`/`ruby_initialize` construction and `RUBYLIB`/`ARGV` setup with static descriptors and first-use lazy materialization.

**Why hgb / novelty.** No pass examines startup tables: `literal_constant` (`src/syntax/parser.blood:520-531`) feeds only loop reduction (`unroll.blood`), and `immutable_items` accepts only direct `Index`/`Length` receivers. `src/emit/constants.blood` repeats the eager pattern with `Option<T>` slots cloned on read. `docs/performance.md` reports 1.0–1.4 ms trivial AOT launches, a 2.429 ms median over 75 programs, and 2.3–2.7 ms for `--runtime blood`; startup is material yet unattributed. Prelinking is not the lever: `prelink(8)` is ELF fixed-slot relocation and adds little on macOS/dyld or a 148 KiB binary.

**Implementation sketch.**
- Extend `immutable_items` to prove every constant read is read-only (index/length/each/sum), with no alias, pass-through, or write; mark dead constants.
- Emit eligible tables as `priv const ...` with bounds/negative-index wrappers; specialize simple readers; fall back to `RArray`. Drop the `arrays` pool/support and dead pushes at `src/emit/compiler.blood:598` when none remain.
- Emit only used `Collections`/`Objects` fields; lazily initialize remaining pools; remove `Constants` `Option`/clone overhead where top-level order proves a slot initialized before use.
- In `src/runtime/runtime.blood` and `src/check/features.blood`, use static core-class descriptors and lazy `ARGV`/`RUBYLIB` state, following the lazy `DISPATCH_SLOTS`/`DECODE_SLOTS` pattern.
- Add a `bench/` startup probe (empty, `puts`, static table, mutable table, interpreter core) recording wall, RSS, and section sizes.

**Prior art / evidence.**
- `prelink(8)`: removes dynamic-linker relocations using fixed ELF address slots; non-portable and ASLR-sensitive.
- `ld.so(8)`: binding is lazy by default (`LD_BIND_NOW` forces eager); not all imported symbols cost at startup.
- Linux MM docs: demand paging and zero pages mean untouched rodata/anonymous pages never fault. [inference] Eager `Vec<i64>` construction is the avoidable dirty-page work.
- LLVM BOLT: profile-guided post-link layout reorders blocks, splits cold functions; hgb currently uses only `--release --opt 3 --lto full`.

**Risks and verification.**
- Ruby constants are mutable/shared; the proof must reject alias, write, pass-through, or unknown call across all methods. Differentially test mutating, aliased, negative-index, empty, and large tables.
- Confirm Blood places `priv const` in read-only data and does not copy it per call; measure text/rodata and compile time.
- Per repo methodology, treat <5% launch differences as noise; rotate order and compare an empty-program baseline.

**Impact / effort.**
- Payoff: small on trivial AOT (process floor dominates), larger for table-heavy programs and interpreter launches.
- Confidence: medium for removing allocations/lookups; low for median launch improvement.
- Effort: medium (analysis, emitter, tests, probe); interpreter lazy init is a separate medium task.

**Open questions.**
- How much of the ~1 ms trivial launch floor and 1.77 MiB RSS is Blood std runtime init versus exec/dyld? An empty-binary breakdown is unmeasured.
- Do benchmark inputs actually carry unused or large `array_constants`? Instrument table counts/sizes before building the pass.

**Sources.**
- [prelink(8)](https://man7.org/linux/man-pages/man8/prelink.8.html) — ELF fixed-slot relocation reduction; not applicable to macOS.
- [ld.so(8)](https://man7.org/linux/man-pages/man8/ld.so.8.html) — lazy symbol binding is default; `LD_BIND_NOW` forces startup resolution.
- [Linux kernel memory concepts](https://docs.kernel.org/admin-guide/mm/concepts.html) — demand paging and zero-filled anonymous pages.
- [LLVM BOLT documentation](https://github.com/llvm/llvm-project/blob/release/20.x/bolt/docs/index.rst) — post-link profile-guided code layout and cold splitting.

---

## 44 — Dense numeric loop versioning for SIMD
**Mechanism.** Recognize single-exit counted `Array.new`/range `.map` and elementwise `while` loops over dense `Array[Float]` or `Array[Integer]`. Hoist one density/nonnegative/alias guard, emit a pre-sized destination with raw `Vec<f64>`/`RArray.data` indexed stores, and keep the existing loop in a `@cold` fallback. Clang can then vectorize with NEON/SSE2/AVX without changing Ruby semantics.

**Why hgb / novelty.** `src/emit/compiler_expr.blood` lowers `.Floats` `Generate`/`MapRange` to `floats[t].push(...)` inside the loop and integer generators to `data.push(...)`; these loop-carried capacity checks inhibit vectorization `[inference]`. Existing `dense_sweep`, `unroll`, `scan`, `float_reads`, and `value_objects` cover scalar/window/sweep cases, not generic elementwise loops; `numeric.blood` helpers stay scalar and cannot vectorize `sin`/`pow`. NaN boxing and pointer tagging are rejected for compiled values—hgb requires full `i64` and uses `u64` pool handles up to `ARRAY_MAX`, not aligned pointers (SpiderMonkey NaN boxes only 32-bit ints). Prefetching is deferred: `llvm.prefetch`/`__builtin_prefetch` is only a hint and Blood exposes no intrinsic.

**Implementation sketch.**
- Add `dense_loops` to `src/passes/`, using sign/identity facts; require a single-exit pure arithmetic/index body with no calls, allocation, stores, or `break`/`next`.
- In `compiler_expr.blood`/`compiler_statements.blood`, emit `Vec.filled(count, 0.0)` or dense `RArray` plus direct `data[i]`; guard `spill.is_empty() && data.len() == size`, nonnegative induction, and no aliasing for in-place writes; skip `array_index` sign checks.
- Vectorize integer copies/comparisons; allow integer arithmetic only when `wide`/range proofs show no trap, otherwise keep scalar.
- Outline fallback into a `@cold` helper like `array_read_slow` in `src/passes/sparse.blood`; verify with `-Rpass=loop-vectorize`, and add any new target flags to `native_cache.blood`'s key.

**Prior art / evidence.**
- LLVM's vectorizer performs runtime alias checks, if-conversion, and scatter/gather; FP reductions vectorize only with fast-math except exact ordered reductions on AArch64/RISC-V.
- SpiderMonkey's `JS::Value` is 64-bit NaN-boxed: 32-bit `Int32`, 47-bit pointers, five tag bits; tags target AArch64 logical immediates and canonical NaN sign differs on x86/ARM.
- V8 pointer compression gives up to 43% heap savings using 31-bit Smis/4 GB heaps; branchless decompression measured 7% slower than branchful on x64.

**Risks and verification.**
- Preserve Ruby FP order, NaNs, and signed zero; avoid FMA contraction—AArch64 may fuse multiply-add where baseline x86-64 does not, so results can diverge by platform.
- Guard dense/length/negative-index/alias/hole/trap cases; fall back unchanged on refusal.
- Check executable growth and startup-dominated 75-program medians; measure scaled loops with the pass disabled/enabled.

**Impact / effort.** Payoff: medium-high on long dense loops (candidate `bm_ao_render`, `bm_nbody`, `bm_so_mandelbrot`; qualification unknown `[inference]`). Confidence: medium. Effort: medium (pass, emitter paths, guard tests, arm64/x86-64 assembly checks).

**Open questions.**
- Which Spinel programs contain qualifying dense array loops? Run `-Rpass` before implementing.
- Is fixed baseline width enough, or is runtime CPU dispatch/AVX2 worth the binary-size and cache-key cost?

**Sources.**
- [LLVM Auto-Vectorization](https://llvm.org/docs/Vectorizers.html) — runtime alias checks; ordered FP reductions limited to AArch64/RISC-V without fast-math.
- [SpiderMonkey `Value.h`](https://hg.mozilla.org/mozilla-central/file/tip/js/public/Value.h) — NaN-box payload limits and AArch64/x86 NaN notes.
- [V8 Pointer Compression](https://v8.dev/blog/pointer-compression) — tagged Smi/pointer layout; branchful beats branchless.
- [LLVM Branch Weight Metadata](https://llvm.org/docs/BranchWeightMetadata.html) — profile/`__builtin_expect` weights drive branch layout.
- [Clang `__builtin_prefetch`](https://clang.llvm.org/docs/LanguageExtensions.html#builtin-prefetch) — prefetch is only a cache hint.

---

## 45 — Frozen-prefix worker arenas, not lock elision

**Mechanism.** `Thread.new` maps are already isolation-first: `share_type`/`check_write` (`src/check/threads.blood`) reject writes to reachable constants, globals and files, while `emit_thread_map` (`src/emit/compiler_analysis.blood`) clones every pool—`arrays`, `floats`, `buffers`, `objects`, `collections`—inside each `for_n_bounded` closure. Split each pool into a read-only-by-proof prefix and a per-worker private suffix: workers borrow shared constants as immutable views, allocate only in their own region, and return the declared scalar, String or fresh array. Chunk the index range so each worker reuses one private arena across items, rewinding between items with the existing arena marks; merge results in input order. Immutable sharing makes lock elision …

**Why hgb / novelty.** `src/passes/arena.blood` assumes main and independent thread roots “never share a heap,” and `array_pool`/`sparse` simply refuse `p.threaded`. A frozen prefix plus private suffixes exploits the proof `check_threads` already computes, removes per-item clone cost, and lets memory passes work on worker-local pools. Ruby Ractors follow the same principle—shareable frozen objects cross without copy, unshareable objects deep-copy unless moved—but hgb can prove read-only reachability statically and skip both copying and locking. No Fiber exists today; `runtime_loop.blood` uses native recursion and `vm.stack` only for diagnostics, so native fiber stacks are not on the current path.

**Implementation sketch.**
- Extend thread analysis to emit a frozen-prefix set (constants plus read-only reachable layouts); lower threaded workers to `(view shared pools, mut local pools)` with index/offset handling.
- In `emit_thread_map`, stop cloning per item; chunk into at most `Tasks.width()` tasks, reusing one private heap per task and clearing scratch between items while retaining outputs.
- Move joined values into caller pools in order; reject any result aliasing a shared handle instead of copying it. Keep the current whole-clone path whenever the proof fails.
- Fiber path: keep interpreter continuations heap-resident on decoded `RubyLoop`/`RubyMethodCode` state rather than allocating native stacks; AOT fibers would require state-machine lowering.

**Prior art / evidence.**
- Ruby Ractor source: `make_shareable` deep-freezes; unshareable sends deep-copy by default, while moving invalidates the sender [observed in docs]. The scaled threaded render still records 104,134 fresh allocations, 51,230,779 explicit copied bytes and 38.05 MiB peak RSS (`docs/performance.md`) [observed].
- jemalloc uses per-thread caches and multiple arenas to avoid synchronization for most allocations, at a fragmentation/memory cost [inference for hgb: worker arenas trade similarly].
- Berger et al. measured region allocators up to 44% faster, with retention overhead; hgb’s scoped marks bound retention.
- GCC transactional memory: HTM is best-effort and needs STM fallback; with no shared mutable data it adds complexity, not speed.

**Risks and verification.** Two-region indexing must reject shared-handle escapes in returns, fields and fresh arrays; if Blood cannot express borrowed immutable `Vec` pools, the clone path must remain default. Verify with `--diff`, existing threaded digests, allocation interception and live-byte ceilings on larger maps.

**Impact / effort.** High for large maps and constants, modest for 8-item maps; confidence medium; effort medium-high.

**Open questions.** What reuse and ordering guarantees does `std.tasks.for_n_bounded` provide? Can Blood safely borrow immutable pool views across threads without hidden copies?

**Sources.**
- [Ruby Ractor docs/source](https://raw.githubusercontent.com/ruby/ruby/master/ractor.rb) — shareable objects cross without copy; unshareable objects deep-copy or move.
- [jemalloc manual](https://jemalloc.net/jemalloc.3.html) — per-thread caches and arenas trade synchronization for fragmentation.
- [Berger et al., Reconsidering Custom Memory Allocation](https://people.cs.umass.edu/~emery/pubs/berger-oopsla2002.pdf) — regions gain up to 44%, with retention costs.
- [GCC Transactional Memory](https://gcc.gnu.org/wiki/TransactionalMemory) — HTM is best-effort, requiring STM fallback.
- [Ruby Fiber docs](https://docs.ruby-lang.org/en/3.4/Fiber.html) — each fiber currently carries a stack.
- [Go FAQ](https://go.dev/doc/faq) — resizable bounded stacks for lightweight concurrency.

Search note: `web_search` returned 429 rate limits on all attempts; primary sources above were fetched directly.  
Skipped: no tests or benchmarks were run (read-only assignment), and Blood’s `std.tasks` internals are outside this repo. Risk: immutable shared views depend on Blood supporting safe borrowed pool access; otherwise chunking alone is the fallback.

---

## 46 — Sampled branch/edge profiles as portable source-level PGO hints

**Mechanism.** During `--profile-out`, extend `hgb-profile-v1` with per-site taken/skipped counts for `if`/`unless`/`while`, plus caller→callee edge counts. Update counters from the existing branch and loop hooks using a flat integer array and a deterministic, globally hashed sampling gate (fixed seed derived from the body digest, no time/ASLR) so only one in *N* events touches the table. Store counts scaled by *N*, saturated, keyed by source digest and token location. AOT emission consumes these ratios to order hot arms first, outline cold arms into `@cold` Blood helpers, and add `@inline` to hot leaves.

**Why hgb / novelty.** `src/profile/profile.blood:59-88` builds a formatted string key and a `Map` lookup on every observed send, and keys object receivers by object identity, producing unbounded entries for object-heavy workloads. `profile_emit.blood:141-176` uses profiles only to select pure-integer runtime workers (`calls >= 2` or backedges); `profile_build.blood` never feeds the AOT `emit` path. The trace hook (`src/runtime/blocks.blood:8-21`) records only a once-per-file presence bit to stderr, while `record_iterations` keeps one scalar. No existing pass in `src/passes/` uses runtime frequencies for layout, inlining, or splitting. Unlike AutoFDO/Propeller, digest keys avoid ELF address maps and remain usable for WASM/cdylib targets.

**Implementation sketch.**
- Bump `RubyProfile` to v2: definitions keyed by source/body digest (file slice, start, length, runtime-source hash, compiler version); add `sites` and `edges`; aggregate receivers by `(klass, class_name)` and sort all arrays for canonical, reproducible JSON.
- Instrument `evaluate.blood`, `blocks.blood`, and `runtime_loop.blood` with a numeric site id resolved from `(line,column,kind)`; use a Weyl/hash sequence to avoid phase aliasing on power-of-two loops, with saturating counters and no per-event allocation or string construction.
- Add `--profile-in FILE` to AOT compile/emit. Join sites by digest; reject or ignore mismatches and low-sample sites; emit likely arm first, extract reliably cold blocks into `@cold` functions while preserving source line metadata, and mark small hot callees `@inline`.
- Validate `NativeTarget` dispatch ranking too: order workers by observed frequency instead of linear install order.
- Verify reproducibility with two identical training runs producing byte-identical profiles, and differential stdout/stderr/exit against an unprofiled build.

**Prior art / evidence.**
- Clang's manual states branch frequencies guide basic-block ordering and function hotness guides inlining; LLVM carries these as `!prof` `branch_weights`.
- AutoFDO converts sampled `perf.evt`/LBR data into LLVM profiles; Propeller uses branch frequencies for whole-program code layout.
- gperftools uses 100 Hz SIGPROF sampling by default; hgb's event-driven gate needs no signals because the interpreter already observes every branch `[inference]`.
- LLVM's context-sensitive PGO requires a second post-inline instrumentation build; hgb could gather caller edges in one interpreter pass `[inference]`.

**Risks and verification.**
- Training inputs bias branch probabilities; require minimum sample counts before outlining and preserve a no-profile fallback. Reordering must not alter evaluation order or diagnostic lines.
- Deterministic gates can alias regular loop periods; test power-of-two trip counts against exact counts. Sampling error should be reported alongside ratios.
- Profiles embed private source today; digest validation must enforce exact-body matches before use.

**Impact / effort.** Payoff: moderate, concentrated in long-running hot loops (short launch benchmarks are startup-bound). Confidence: medium. Effort: medium (runtime hooks, schema, emit pass, tests).

**Open questions.**
- Can Blood consume branch weights/feedback directly, or do `@cold`/`@inline` and source order sufficiently steer layout?
- How should cold outlining carry Ruby line/column diagnostics and rescue boundaries?

**Sources.**
- [Clang User's Manual — PGO](https://clang.llvm.org/docs/UsersManual.html#profile-guided-optimization) — branch/function hotness guides layout and inlining; sample PGO workflow via perf/AutoFDO.
- [LLVM Branch Weight Metadata](https://llvm.org/docs/BranchWeightMetadata.html) — `!prof` metadata represents branch likelihood as `branch_weights`.
- [google/autofdo](https://github.com/google/autofdo) — converts sampled perf/LBR profiles into LLVM profile data.
- [google/llvm-propeller](https://github.com/google/llvm-propeller) — profile-guided relinking and whole-program code layout.
- [gperftools CPU profiler](https://gperftools.github.io/gperftools/cpuprofile.html) — default 100 Hz SIGPROF sampling and run-time toggles.

Skipped: web search providers were rate-limited/unavailable; primary docs were fetched directly. Risk: `@cold`/source ordering may matter less than LLVM block placement if Blood reorders emitted code.

---

## 47 — Incremental method-fact delta stream shared by viewer and browser worker

**Mechanism.** Keep each method’s analyzed artifacts—folded/typed expression DAG, `ProofDecision`/`ProofStep`, structured pass decisions, and emitted Blood byte ranges—keyed by a Blake3 digest of its source slice plus its callees’ signature digests. On an edit, re-analyze only the changed method and its reverse-call-graph dirty closure; unchanged methods contribute cached facts and offsets remapped through a line diff. Send consumers a versioned delta (`revision`, changed method blocks, removed IDs) instead of another complete source/snapshot. `native_cache.blood` already proves Blake3-keyed content caching is house style.

**Why hgb / novelty.** `src/drive/inspect.blood` re-lexes, parses, folds, type-checks, and emits the whole file per call, returning a full `Snapshot`; `tools/web/main.blood` serializes all nodes, tokens, proof and traces, while `site/blood-worker.js` instantiates fresh WASM memory per non-`h` request. `site/visibility.js` resends both revisions for semantic diff; `viewer/main.blood` rebuilds `Graph` from scratch. Existing passes only record decisions as strings in `src/passes/optimize.blood` (`Passes.decisions`/`report`), so the browser cannot show structured bounds/forwarding/arena decisions—only fold/inline derived in `tools/web/main.blood`. Incremental method-fact reuse and a delta protocol are unexplored; existing native caching is whole-binary only.

**Implementation sketch.**
- Split `inspect_stages` into per-method analysis products; hash body/signature with `std.hash.blake3`; dirty reverse callers when inferred signatures change.
- Add public `PassDecision { node, pass, action, reason, line, column }` and `AnalysisDelta` beside `Snapshot`; expose typed structs to `viewer/` and JSON in `tools/web/`.
- Extend `blood-worker.js` to keep a revision-indexed fact cache in worker memory; on version mismatch fall back to full analysis. Reuse compiled `WebAssembly.Module`, not stale instances.
- Patch `site/lab.js` proof tree and `viewer/graph.blood` nodes by stable IDs/local IDs; keep DOM/canvas focus when unrelated methods change.
- Add exact match tests: full snapshot versus delta-applied snapshot across edits and errors.

**Prior art / evidence.**
- rust-analyzer keeps inputs in memory, accepts small file deltas, and requires “typing inside a function body never invalidates global derived data”.
- Salsa records dependencies and compares new outputs to old ones (“backdating”), stopping invalidation when output is unchanged.
- Tree-sitter demonstrates incremental syntax updates, but hgb’s coarse method boundary may be simpler and sufficient `[inference]`.
- MDN confirms worker messages use structured clone (copied) and compiled `WebAssembly.Module` is shareable/instantiable repeatedly.

**Risks and verification.**
- Whole-program type inference means signature or global-constant changes can invalidate callers; require transitive closure tests and a full-rebuild fallback on cache ambiguity.
- Cached offsets become stale after edits; verify delta application against fresh `hgb.inspect` on randomized edits.
- Skipped: no prototype or benchmark; payoff depends on measuring current WASM analysis latency.

**Impact / effort.** Payoff: interactive typing-grade analysis and stable visual diff without full re-parse. Confidence: medium-high. Effort: medium (refactor + protocol + worker cache + UI patching).

**Open questions.** Should cache live in worker JS (simpler, duplicated with native) or inside a persistent Blood WASM store? Is method granularity enough, or are file-global constant bindings frequent enough to force full runs?

**Sources.**
- [rust-analyzer Architecture](https://rust-analyzer.github.io/book/contributing/architecture.html) — delta inputs, lazy derived model, function-body edit invariance.
- [rust-analyzer: Three Architectures for a Responsive IDE](https://rust-analyzer.github.io/blog/2020/07/20/three-architectures-for-responsive-ide.html) — indexing/header/query trade-offs; laziness plus incrementality.
- [Salsa: The “red-green” algorithm](https://salsa-rs.github.io/salsa/reference/algorithm.html) — dependency revisions and output backdating.
- [MDN: Using Web Workers](https://developer.mozilla.org/en-US/docs/Web/API/Web_Workers_API/Using_web_workers) — messages are copied via structured clone unless explicitly transferred.
- [MDN: WebAssembly.Module](https://developer.mozilla.org/en-US/docs/WebAssembly/Reference/JavaScript_interface/Module) — compiled module is stateless, shareable, and instantiable repeatedly.
- [Tree-sitter Introduction](https://tree-sitter.github.io/tree-sitter/) — incremental syntax-tree updates on edits.

---

## 48 — Offline superoptimized peephole tables for hgb's checked integer DAGs

**Mechanism.** Harvest straight-line integer expression DAGs from hgb's typed AST/emitted Blood, canonicalize them (slot/constant renaming, commutative ordering), and search offline for cheaper equivalents. Enumerate by cost up to 3–4 ops, or use STOKE-style MCMC for longer snippets; prefilter with random test vectors, then prove candidates under hgb semantics: signed i64 wrap/trap, floor `%`, `integer_shift` assertions, div-by-zero. Emit verified rules into a versioned table consulted by a pass.

**Why hgb / novelty.** `fold.blood` only folds constants; `affine.blood`, `modular_fold`, `parity.blood`, and `xor_stride.blood` are hand-written recognizers for individual loop shapes. Nothing extracts from `emitter_expr`, canonicalizes expressions, or searches/proves alternate straight-line code. Superoptimizing a source-to-source compiler's explicit-trap expressions is distinctive: rules stay portable across native, WASM and cdylib, and trap semantics are part of equivalence. Likely targets: residue/`%`-by-literal and guarded index expressions in `affine_math.blood`, `modular_fold`, `scalar_updates.blood`, and hash/render paths.

**Implementation sketch.**
- Extractor: after inference/`fold`, build an SSA view of pure `.Int` expressions (literals, reads, binary ops) with source node ids; reuse `Wide`/`SlotFact` range facts as guards.
- Offline synthesizer (dev tool, not in `hgb` runtime): canonical enumerator or MCMC over `{+,-,*,%,&,|,^,<<,>>,cmp}` plus small constants; two-phase correctness-then-cost as in STOKE; memoize queries à la Souper.
- Oracle: Z3 bitvectors with explicit trap predicates; require equal values *and* identical trap sets for all inputs; reject if preconditions are unproven.
- Generated Blood match table keyed by canonical shape+guards, applied during emission or as a pass option; rule hits logged under `--inspect --optimizations`.
- Cost model: static Blood weights (wide-div > div > mul > bitops), optionally calibrated by the repo's A/B rule (3 warmups/15 launches) on `bench/programs/integer.rb`, `indexed.rb`.

**Prior art / evidence.**
- STOKE combines Hamming-distance testcase cost with a latency heuristic inside MCMC; synthesis and optimization phases are separate; 1.6x faster than gcc -O3 on the Montgomery kernel, 16 lines shorter.
- Souper uses SMT + CEGIS for LLVM integer peepholes: ~7,900 distinct optimizations across 85k applications building LLVM, clang 4.4% smaller, but 5–25x cold compile overhead and one 2%-slower binary.
- Alive2 shows why trap/UB modeling matters: bounded translation validation found 47 LLVM bugs; it checks refinement, not plain equality.
- Bansal & Aiken canonicalize, fingerprint via 2 random testvectors, and verify with SAT offline, then index rules for fast lookup; 1.7–10x kernel speedups. `[inference]` hgb's monomorphic signatures and ~10-op integer set make enumeration far cheaper than LLVM's.

**Risks and verification.** Trap mismatch and signedness/floor-mod corners (`MIN % -1`, shift overflow, wide slots) are the main unsoundness risks; model them and mirror `test/optimizations/affine.rb`: CRuby differential, `--passes none` baseline, explicit overflow-failure cases. Keep synthesis offline/cached; add an independent evaluator check because solver trust is a dependency. Any required range fact that cannot be proven must keep the original path.

**Impact / effort.** Payoff: verified peepholes for integer-heavy benches, notably literal-modulus loops; `[inference]` likely single-digit % on `indexed`/`integer`, uncertain elsewhere. Confidence: medium. Effort: high for a general tool; medium for a `% m`-by-literal pilot.

**Open questions.**
- How much does Blood's native/WASM optimizer already simplify these expressions?
- Should the first table target native or WASM cost?

Skipped: no builds or measurements were run; web_search was provider-rate-limited, so primary PDFs/READMEs were read directly. Risk: Z3-oracle trust and unmodeled backend costs remain until measured.

Sources:
- [Souper](https://arxiv.org/pdf/1711.04422) — SMT/CEGIS synthesis, caching, results and soundness caveats.
- [STOKE](https://theory.stanford.edu/~aiken/publications/papers/asplos13.pdf) — stochastic cost function, MCMC moves, two-phase search.
- [Bansal & Aiken, ASLOS'06](https://theory.stanford.edu/~aiken/publications/papers/asplos06.pdf) — canonicalization, fingerprinting, offline optimization database.
- [Alive2](https://web.ist.utl.pt/nuno.lopes/pubs/alive2-pldi21.pdf) — bounded translation validation and UB/refinement semantics.
- [Souper README](https://github.com/google/souper) — pass integration and persistent query cache.

---

## 49 — Eager closure-free fusion of `map` value-block pipelines

**Mechanism.** Recognize an inline `map` producer (`Builtin("map", ...)` or `MapRange`) whose result is consumed once by `sum`/`count`/`map`/`length`, or by the statement loop generated from `.each`, and emit one checked loop over the source. Bind the map parameter to the source element (or `start+i`), evaluate the map body, then bind and evaluate the consumer in the same iteration without storing an intermediate array. hgb's blocks are inline AST with `Param` slots, not closures (`parser_program.blood:519-590`), so this is body substitution rather than a runtime stream abstraction.

**Why hgb / novelty.** `Integer#times`, `Range#each`, `Array#each`/`each_with_index` already become counter loops (`parser_statement.blood:292-360`, `parser.blood:350-415`), leaving `map` as the materializing iterator. Its allocation and consumers live in `emitter_builtin` (`compiler_calls.blood:66-160`) and `MapRange` (`compiler_expr.blood:114-168`): `map` builds an array, then `sum`/`count`/`sort_by` re-read it. Existing passes miss these chains: `unroll.blood` only constant-array accumulators, `array_pool.blood`/`arena` recycle an already materialized generator, and `chain.blood` caches linked folds; crucially, value-block loops are emitted directly rather than as `Statement`s, so `range_sum`/`scan`/`scalar_updates`/`preheader` never inspect them. `select…

**Implementation sketch.**
- Add a post-inference/pre-emit `pipeline` recognizer (or `Pipeline` path in the emitter gated as `fuse`) for nested `map→sum/count/map`, plus `Bind(t = map)` followed by a single-use `each` loop; reject aliased, escaped, or multiply read temporaries.
- Guard: producer body pure, side-effect-free and total; producer reads disjoint from consumer writes; source array not mutated; preserve live `Length` reads and range `range_length`/`ARRAY_MAX` traps. Reuse `kernel_value`/`private_kernel`, `reads_slot`, alias scans, and `Passes.facts` for overflow proofs.
- Emit one loop using existing `emitter_expr` on both bodies; no runtime helper changes. Start with dense integer arrays/ranges; extend later to typed object arrays and `sort_by`.
- Add a pass/report decision and `--inspect --optimizations` reason, keeping decision order stable under `--limit`.

**Prior art / evidence.**
- Stream fusion (Coutts et al., ICFP 2007) eliminates intermediate lists through `stream`/`unstream` rewrites, but its text notes intermediate `Step` values remain for later optimization and flags strictness/bottom correctness; hgb knows concrete strictness, so direct eager fusion is simpler.
- Ruby's `Enumerator::Lazy` exists to avoid intermediate arrays, but Monoruby issue #2627 reports `lazy.map{}.first` costs 5,154–7,422 instructions per element versus 84 for plain `map`; `[inference]` importing lazy streams into hgb would trade allocation for interpreter-like overhead.
- Rust `Iterator::map` returns a lazy `Map` adapter consumed directly by `Sum`, and MLIR Linalg performs producer-consumer fusion using iteration spaces and dependence order; `[inference]` hgb needs the same order discipline over one concrete signature.

**Risks and verification.**
- Ruby completes all `map` iterations before any consumer block; interleaving changes results if the consumer mutates the source or producer-read locals, and can reorder checked-overflow traps. Output regions flush before traps, so trap order is observable; require disjoint read/write sets and fall back otherwise.
- Preserve nil/hole behavior, live array length, and range-size traps. Test apply/refuse cases (constant and range chains, mutating consumer, logged blocks from `test/language/records.rb`, non-total arithmetic, aliased temp), CRuby `--diff` at range boundaries, pass-control deltas, and decision reports.

**Impact / effort.**
- Payoff: medium, workload-dependent; removes one allocation and one full read pass per fused `map` stage.
- Confidence: high for pure/total dense-integer chains; medium for broad idiomatic coverage.
- Effort: medium (~one emitter/pass branch plus guards and tests); larger if value blocks are lowered into `Statement` IR.

**Open questions.**
- Should fused pipelines be routed through the existing `Statement` IR so `range_sum`/`cycle_sum`/`progression` can closed-form `(a..b).map{...}.sum{...}`, or keep fusion emitter-local?
- If `select`/`filter_map` are added, lower predicates directly into the fused stage instead of lazy objects; decide whether `sort_by` fusion is worth materializing keys.

**Sources.**
- [Stream Fusion: From Lists to Streams to Nothing at All (Coutts et al., 2007)](https://www.cs.tufts.edu/~nr/cs257/archive/duncan-coutts/stream-fusion.pdf) — stream/unstream fusion rules, `Step` elimination, strictness caveats.
- [Ruby `Enumerator::Lazy` docs](https://docs.ruby-lang.org/en/master/Enumerator/Lazy.html) — lazy chains explicitly avoid intermediate arrays.
- [Monoruby issue #2627](https://github.com/sisshiki1969/monoruby/issues/2627) — measured per-element overhead of Ruby lazy enumerators.
- [MLIR Linalg dialect](https://mlir.llvm.org/docs/Dialects/Linalg/) — producer-consumer fusion and dependence-based legality.
- [Rails at Scale: YJIT 3.4](https://railsatscale.com/2025-01-10-yjit-3-4-even-faster-and-more-memory-efficient) — CRuby's work on `Array#each/#map/#select` block-call overhead.
- [Rust `Iterator` docs](https://doc.rust-lang.org/std/iter/trait.Iterator.html#method.map) — lazy iterator adapters composed into zero-intermediate pipelines.

Skipped: executable benchmarks (read-only research). Risk: the effect/trap-order and alias guard is the main implementation cost and determines real-world coverage.

---

## 50 — Proof-Carrying Optimization Facts

**Mechanism.** Build one shared `Fact` ledger from the three existing analyses: path outcomes from `PathAnalysis`/`PathCursor` (with `Complete`/`Incomplete` status), ownership/effect rows produced by `sight_expr`/`sight_row` (alias, copy, mutate, route), and revision-stable `sight_key` matches from `compare_sights`. Each applied pass rewrite emits a certificate naming its required fact IDs, source spans, before/after expression or sight key, and analysis completeness. On a new source revision, certificates whose hypothesis keys were removed or changed are invalidated and the pass falls back or re-runs.

**Why hgb / novelty.** `src/passes/optimize.blood` passes only a boolean `valid` to `choose_pass` and writes prose to `s.report`; passes independently re-derive guards such as `loop_guard`, `sight_storage`, and `kernel_value`. Meanwhile `src/drive/visibility.blood` already produces location-independent `Sight` rows and ordered matching, and `src/drive/semantic_diff.blood` explicitly reports that unchanged facts do not prove equivalence. No existing pass consumes `Visibility`, `PathAnalysis`, or diff keys; proof-carrying facts make those analyses reusable for guarded decisions (`forward`, `arena`, `invariant_call`) and cross-revision validation without adding another loop optimization.

**Implementation sketch.**
- Add `src/verify/facts.blood`: canonical `Fact { id, scope, node_or_slot, kind, key, status, completeness, span }`; project `Sight`, path `PathFact` values, and effect routes into it; reuse the location-free `sight_key` format.
- Build the ledger after fold/check in `src/emit/compiler.blood`; store fact IDs in `Passes` and extend `choose_pass` to accept obligations. Apply only when every obligation is `Proved` and `Complete`; record a `Rewrite` certificate on success, otherwise keep the current ordinary path.
- Serialize certificates through `--inspect --optimizations` (JSON) and a sidecar artifact, not embedded Blood, so runtime code is unchanged.
- In `src/drive/semantic_diff.blood`, reuse `compare_sights` to compare certificate hypothesis sets across revisions; mark stale certificates and invalidate cached pass decisions. A small replay in `src/verify/` re-derives facts and checks spans/keys, failing closed on gaps.

**Prior art / evidence.**
- Alive2 performs bounded SMT translation validation per LLVM pass, found 47 bugs (28 fixed), and over-approximates unsupported features to avoid false alarms; its README states it does not support inter-procedural transformations.
- CompCert proves whole-compiler semantics in a proof assistant; release 3.15 notes that more precise value analysis improved constant propagation and redundant-cast elimination, showing how analysis facts directly gate optimizations.
- LLVM exposes alias facts through an analysis-manager query API with invalidation rather than per-rewrite certificates; `[inference]` hgb's whole-program/inter-procedural scope makes deeper SMT per pass costly, so a lightweight fact ledger with fail-closed fallback fits better.

**Risks and verification.**
- Effect rows are potential effects and path analyses may be `Incomplete`; only complete/proved facts may gate rewrites. “No tracked facts changed” must remain hypothesis stability, not equivalence.
- Folding rewrites spans; identity must stay scope/sight-key based, not line/column based, and unknown or `unlinked` routes must disable any affected certificate.
- Verify with pass-off differential (`--passes none` versus enabled) and add regressions where a new store/alias flips an ownership Sight and disables `arena`/`forward`; keep existing generated-runtime checks unchanged.

**Impact / effort.** Payoff: auditable guards plus selective cross-revision reuse and new proof-backed decisions; runtime gains depend on newly enabled guards. Confidence: medium. Effort: medium-high.

**Open questions.**
- Which passes benefit most from certificate reuse versus simply sharing fact derivation (`arena`/`local` are ownership-heavy candidates)?
- Is local fact replay sufficient, or should `verify` optionally invoke a bounded semantic diff check for rewritten methods?

**Sources.**
- [Alive2 repository](https://github.com/AliveToolkit/alive2) — translation validation tools; README notes no inter-procedural support.
- [Alive2 PLDI 2021 paper](https://web.ist.utl.pt/nuno.lopes/pubs/alive2-pldi21.pdf) — bounded SMT refinement, UB modeling, 47 bugs found.
- [CompCert](https://compcert.org/) — verified compiler with machine-checked semantics and value-analysis-driven optimizations.
- [LLVM Alias Analysis](https://llvm.org/docs/AliasAnalysis.html) — alias queries exposed through analysis infrastructure.

*Skipped: no benchmarks or source edits; web_search providers were rate-limited, so evidence comes from directly fetched primary documents. Risk: certificates validate recorded hypotheses, not full semantic equivalence.*
