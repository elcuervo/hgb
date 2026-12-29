# Native compiler optimizations

Status: implemented and measured, 2026-12-29. See the [full 75-program comparison](../performance.md#full-native-comparison-2026-12-29) and [scaled memory tests](../performance.md#memory-before-and-after).

## Baseline

In the [December 28 baseline](https://github.com/elcuervo/hgb/blob/1d2fbea3c0b42b7984f5c67c4ac0ad8fe36d34a5/site/native.csv), the three slowest hgb programs accounted for 307.2 ms of the 809.4 ms sum of medians. All three build strings. That made string construction worth profiling first.

| Spinel input | hgb median | hgb executable | First question |
| --- | ---: | ---: | --- |
| `bm_threaded_render` | 174.26 ms | 418,147 B | How many bytes get copied from spans into bodies, messages and pages? |
| `bm_template_render` | 70.38 ms | 168,419 B | How often does the page buffer grow as helpers append to it? |
| `bm_csv_build` | 62.52 ms | 201,571 B | How many temporary strings survive only until the next append? |

## What changed

- **Buffer growth (`reserve`).** Count UTF-8 bytes across `<<` chains on one stable receiver. For a zero-based traversal calling an append-only helper, count the guaranteed literal bytes per item, using the shorter arm of a conditional. Reject observers, rebinding and unknown calls. Skip speculative reservations above 8 MiB. The page and its aliases keep the same handle.
- **Temporary strings (`local`).** Format machine integers directly into a buffer. Stage interpolation arguments in Ruby order before writing. Keep normal conversions for buffers, wide integers and other non-scalar values. Single-byte searches can borrow immutable text. Literal ASCII replacements can stream into the destination; backreferences still use Ruby replacement semantics. Borrow text arguments only during a call and move final field bindings into their objects, so a span survives `Thread.pass`.
- **Native code.** Emit complete string and reference array literals after evaluating their elements. Omit unused dictionary pools and their clone/drop code. Share decimal line output through a 21-byte stack buffer, including the sign and newline. Sharing *every* append saved code but slowed the template trial by 21–24%; only multi-piece writes use the shared path.

- **Loop memory (`arena`).** Reclaim temporary objects, reference arrays and mutable strings at the end of eligible inner loops in the main program and independent workers. Appending a handle to an older array keeps that iteration alive, including through helper calls. Carried references, mutable reference fields and indexed buffer arrays block this optimization.

Inspect individual decisions with the [pass controls](../guides/optimizations.md).

## Allocation evidence

Before the loop memory change, separate, untimed macOS arm64 runs intercepted allocation, reallocation and explicit copy calls from the executable. Values are medians of three launches. These counters exclude inlined stores and allocator-internal moves. Peak is the largest worker's live requested bytes, not RSS.

| Input | Fresh allocations, before → after | Reallocations | Explicit bytes copied | Peak bytes |
| --- | ---: | ---: | ---: | ---: |
| 1,200 template pages | 1,206 → 1,206 | 6,021 → 2,421 | 638,543 → 493,339 | 2,568,328 → 2,568,328 |
| 16,000 CSV rows | 16,007 → 16,007 | 23 → 23 | 735,882 → 751,882 | 1,939,248 → 1,939,312 |
| 4 threads × 2 requests | 104,139 → 104,134 | 23,342 → 25,262 | 56,079,323 → 51,230,779 | 14,161,664 → 14,161,424 |

The last template page grew twice instead of five times. CSV copied 2.2% more bytes without adding allocations. The threaded run transferred each full span twice instead of three times (16,673,280 vs 25,009,920 bytes), but made 1,920 more small reallocations. Its four positional digests and byte counts matched CRuby. Less copying alone is not a throughput claim.

## Acceptance criteria for future changes

- Add a focused analysis test and a CRuby differential regression for each new proof and refusal case. Keep the ordinary path when the proof fails. Expose the decision through `--inspect --optimizations` and isolate it with [pass controls](../guides/optimizations.md).
- Compare the same hgb revision with the candidate pass disabled and enabled. Check a trusted program with `--diff` before timing; compare exit status and both streams, preserving the existing `bm_sort_by` timing exception. Use the full 75-program comparison only for a release candidate.
- Require a repeatable improvement in the targeted metric. Use three warmups and 15 measured launches per binary, then reverse the order. Treat a time difference under 5% as inconclusive unless an independent allocation or copy count confirms the mechanism. Investigate any repeatable time or peak-memory regression above 5% and report changes in both median and total binary bytes.
- Publish the measurements, including regressions and skipped cases. Keep build time separate from executable startup and runtime. Update the website only after the measured binaries and correctness checks refer to the same revision.
