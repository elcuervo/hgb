# hgb optimization history

Status: historical — immutable record of optimization checkpoints, measurements, and experiments. Paths and links in this page refer to the repository layout at the time each checkpoint was written; see [Performance](../performance.md) for the current methodology and summary and [Rails verification plan](../plans/rails-verification.md) for the separate Rails roadmap. General lowering remains the fallback. Arbitrary-precision arithmetic is selective; inheritance and unrestricted block control flow remain outside the AOT subset.

## Native comparison, 2026-12-28

Both compilers passed CRuby 4.0.10 preflight on all 75 unmodified [Spinel 2026.12.22.1 programs](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) and the local `arrays`, `loop` and `puts` workloads. All stdout matched byte for byte. Only `bm_sort_by` needed the runner's variable timing check on stderr.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Spinel release | 75/75 | 2.42× | 1.67× | 809.399 | 2446.003 |
| Local | 3/3 | 4.37× | 3.09× | 3.910 | 20.442 |
| Combined | 78/78 | 2.48× | 1.74× | 813.308 | 2466.445 |

Apple M5 Pro, Blood 0.0.25, Apple clang 21, Hyperfine 2.0.0. Compilation and output checks finished before serial timing. Each pair used `bench/spinel.rb`'s no-shell measurement, hgb first, three warmups and 15 measured runs per executable, including startup. Speedup is Spinel's median divided by hgb's median.

The complete run had one loss: `bm_setivar_object` (6.118 vs 6.012 ms). After optimizing repeated XOR updates, this was the only program whose generated Blood changed. Both executables were rebuilt, checked against CRuby and remeasured (1.224 vs 5.765 ms). The table uses that pair and retains the other 77 measurements, whose generated Blood was byte-identical.

Nine wins were under 5%. The narrowest, `bm_setivar`, was 6.370 vs 6.392 ms. These are observed median wins, not evidence that all 78 will win on every run.

## Historical RubySpec and native performance after `fbed6b2123`

### Native Ruby coverage

Both builds ran the [same adapter and pinned upstream suites](../guides/differential-testing.md#rubyspec-differential-checks) under CRuby 4.0.10. Each row counts whole examples. The new selection adds `String#start_with?`; the adapter can now express both prefix and suffix predicate assertions. On the 67-file cohort that moved six previously unsupported examples into compiler rejections at the checkpoint. No example was dropped.

| Selection | Compiler | Native match | Compiler rejection | Adapter unsupported | Failed probe |
|---|---|---:|---:|---:|---:|
| 40 files, 261 examples | `fbed6b2123` | 104 | 58 | 99 | 0 |
| 40 files, 261 examples | Current | 104 | 58 | 99 | 0 |
| 67 files, 618 examples | `fbed6b2123` | 182 | 186 | 250 | 0 |
| 67 files, 618 examples | Current | 202 | 166 | 250 | 0 |
| 68 files, 631 examples | `fbed6b2123` | 182 | 196 | 253 | 0 |
| 68 files, 631 examples | Current | 206 | 172 | 253 | 0 |

Retained all 182 matches. The 24 additional matches cover Ruby 4 selectors for `strip`, `lstrip` and `rstrip` (15), `end_with?` (5) and `start_with?` (4). The 206 matching examples exercise 503 expectations. Of 253 unsupported examples, 71 require context hooks and 182 require other fixtures, matchers or bodies. Destructive string operations, encoding conversion and heterogeneous arrays still account for compiler rejections.

### Native changes

- Reduce repeated additions of stable integer fields with checked arithmetic. Preserve zero iterations, nil reads and intermediate overflow rather than inferring safety from the final sum.
- Reuse string keys and combine lookup and update for eligible frequency counts. Keep small parameter hashes compact. Same-index integer array updates retain checked arithmetic and the ordinary path for missing or sparse elements.
- These measurements include the working tree’s separate carried-array and wide-integer changes. They do not isolate the speedup attributable to an individual optimization.

### Paired measurements

All 75 unmodified programs from [Spinel 2026.12.22.1](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) passed the CRuby 4.0.10 comparison: 74 byte-exact, plus the validated variable timing stream from `bm_sort_by`. Both compilers passed the preflight before timing. Apple M5 Pro, Blood 0.0.25, Apple clang 21, Hyperfine 2.0.0, no shell, three warmups and 15 measured runs per executable. Process startup included, compilation excluded. Speedup = Spinel median / hgb median. Counts use raw samples, not rounded table entries.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| All programs | 49/75 | 1.91× | 1.12× | 899.796 | 2431.102 |
| Earlier 68 programs | 45/68 | 1.92× | 1.11× | 612.120 | 1995.219 |
| Seven added at `61afac242a` | 4/7 | 1.84× | 1.24× | 287.676 | 435.883 |
| Both medians above 5 ms | 29/30 | 1.73× | 1.60× | 808.086 | 1746.547 |
| Without `range_each` and `histogram` | 47/73 | 1.71× | 1.11× | 896.808 | 2081.763 |

At the 1.05× threshold, 41 favored hgb, 23 favored Spinel, and 11 were close. This is a magnitude threshold, not a statistical test. Short runs are sensitive to startup costs. The checkpoint measurements below were taken separately, not as a controlled A/B comparison.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 29.121 | 29.672 | 1.02× |
| `bm_ao_render` | 33.449 | 41.479 | 1.24× |
| `bm_attr_accessor` | 1.117 | 23.786 | 21.30× |
| `bm_bigint_fib` | 1.507 | 1.286 | 0.85× |
| `bm_binary_trees` | 2.008 | 2.512 | 1.25× |
| `bm_csv_build` | 63.006 | 140.372 | 2.23× |
| `bm_csv_process` | 36.510 | 89.978 | 2.46× |
| `bm_fannkuch` | 1.797 | 1.396 | 0.78× |
| `bm_fasta` | 1.779 | 1.488 | 0.84× |
| `bm_fib` | 1.326 | 13.354 | 10.07× |
| `bm_gcbench` | 28.792 | 129.889 | 4.51× |
| `bm_getivar` | 1.566 | 1.214 | 0.78× |
| `bm_getivar_module` | 1.461 | 1.199 | 0.82× |
| `bm_handle_read_loop` | 22.683 | 91.057 | 4.01× |
| `bm_handle_readonly_param` | 14.038 | 27.566 | 1.96× |
| `bm_hash_delete` | 17.056 | 363.130 | 21.29× |
| `bm_histogram` | 1.895 | 131.639 | 69.48× |
| `bm_huffman` | 4.548 | 4.401 | 0.97× |
| `bm_inline` | 1.402 | 26.944 | 19.21× |
| `bm_io_wordcount` | 9.008 | 17.372 | 1.93× |
| `bm_jekyll_lite` | 1.487 | 1.339 | 0.90× |
| `bm_json_lib_parse` | 15.514 | 18.241 | 1.18× |
| `bm_json_parse` | 10.179 | 20.197 | 1.98× |
| `bm_keyword_args` | 1.618 | 1.421 | 0.88× |
| `bm_life` | 4.614 | 12.346 | 2.68× |
| `bm_linked_list` | 3.092 | 16.638 | 5.38× |
| `bm_loops_times` | 6.564 | 19.560 | 2.98× |
| `bm_mandel_term` | 2.411 | 1.725 | 0.72× |
| `bm_matmul` | 3.157 | 3.399 | 1.08× |
| `bm_micro_lisp` | 1.611 | 1.287 | 0.80× |
| `bm_nbody` | 1.686 | 1.316 | 0.78× |
| `bm_nested_loop` | 3.272 | 1.096 | 0.33× |
| `bm_nil_recv_loop` | 1.081 | 30.340 | 28.07× |
| `bm_nqueens` | 1.927 | 4.879 | 2.53× |
| `bm_object_new` | 2.155 | 1.592 | 0.74× |
| `bm_object_new_init` | 2.146 | 1.614 | 0.75× |
| `bm_object_new_no_escape` | 1.847 | 1.530 | 0.83× |
| `bm_partial_sums` | 2.852 | 9.915 | 3.48× |
| `bm_pidigits` | 1.738 | 1.336 | 0.77× |
| `bm_point_in_polygon` | 11.369 | 24.999 | 2.20× |
| `bm_poly_cells` | 1.611 | 1.335 | 0.83× |
| `bm_range_each` | 1.093 | 217.700 | 199.17× |
| `bm_rbs_items` | 2.989 | 6.318 | 2.11× |
| `bm_rbs_items_control` | 1.488 | 2.532 | 1.70× |
| `bm_rbtree` | 8.135 | 12.515 | 1.54× |
| `bm_reader_index` | 58.214 | 96.619 | 1.66× |
| `bm_ruby_xor` | 19.254 | 37.433 | 1.94× |
| `bm_send_bmethod` | 1.580 | 1.211 | 0.77× |
| `bm_send_cfunc_block` | 1.164 | 30.188 | 25.94× |
| `bm_send_rubyfunc_block` | 30.906 | 31.195 | 1.01× |
| `bm_setivar` | 5.598 | 5.670 | 1.01× |
| `bm_setivar_object` | 5.548 | 5.637 | 1.02× |
| `bm_setivar_young` | 5.642 | 5.667 | 1.00× |
| `bm_sieve` | 1.561 | 8.568 | 5.49× |
| `bm_sinatra_mini` | 1.693 | 1.279 | 0.76× |
| `bm_so_lists` | 3.057 | 11.515 | 3.77× |
| `bm_so_mandelbrot` | 13.513 | 13.963 | 1.03× |
| `bm_sort_by` | 2.882 | 2.813 | 0.98× |
| `bm_spectral_norm` | 1.891 | 1.516 | 0.80× |
| `bm_splay` | 6.511 | 7.224 | 1.11× |
| `bm_stark_field` | 45.184 | 44.381 | 0.98× |
| `bm_str_concat` | 1.739 | 1.509 | 0.87× |
| `bm_str_readonly_param` | 1.701 | 1.902 | 1.12× |
| `bm_structaref` | 1.627 | 2.208 | 1.36× |
| `bm_structaset` | 5.438 | 5.702 | 1.05× |
| `bm_sudoku` | 2.787 | 2.290 | 0.82× |
| `bm_tak` | 9.198 | 10.072 | 1.09× |
| `bm_tarai` | 7.682 | 8.045 | 1.05× |
| `bm_template` | 16.050 | 48.845 | 3.04× |
| `bm_template_render` | 72.044 | 142.084 | 1.97× |
| `bm_threaded_render` | 192.578 | 241.333 | 1.25× |
| `bm_throw` | 1.316 | 1.234 | 0.94× |
| `bm_tree_walker` | 2.671 | 87.939 | 32.93× |
| `bm_tree_walker_frames` | 9.300 | 16.651 | 1.79× |
| `bm_wordfreq` | 1.761 | 1.510 | 0.86× |

### What remains

**49 wins, 26 losses.** The goal of winning every program is not met. Relative to the separately measured checkpoint, no losses became wins; `jekyll_lite` and `sort_by` went from wins to losses. The geometric mean declined from 1.96× to 1.91× and the median from 1.18× to 1.12×. Both medians were below 5 ms on 25 losses and below 2 ms on 18. The largest absolute deficits were `nested_loop` (3.272 vs 1.096 ms); `stark_field` (45.184 vs 44.381 ms); `mandel_term` (2.411 vs 1.725 ms).

The `nested_loop` samples drifted during measurement: hgb took 4.951 ms on the first measured launch and 2.951 ms on the last. The table retains every sample; it is not evidence of a stable 3× difference. `wordfreq` (1.761 vs 1.510 ms), `huffman` (4.548 vs 4.401 ms) and `sinatra_mini` (1.693 vs 1.279 ms) remained slower than Spinel despite the changes to counting and small hashes.

For `puts 42`, three warmups and 31 measured launches per executable gave hgb/Spinel medians of 1.349/1.143 ms with hgb first and 1.108/1.078 ms with Spinel first. Startup is included in every result; this control is not a correction factor.

## Historical RubySpec and native performance at `fbed6b2123`

### Native Ruby coverage

[Run the comparison](../guides/differential-testing.md#rubyspec-differential-checks) with CRuby 4.0.10. Both compilers used the same pinned RubySpec and MSpec checkouts and **identical translated probes**, including the new identity and class predicates and MSpec's shared method selector. Counts are complete upstream examples in the selection, not files, assertions or all of RubySpec.

| Selection | Compiler | Native match | Compiler rejection | Adapter unsupported | Failed probe |
|---|---|---:|---:|---:|---:|
| Original 40 files, 261 examples | `55789560b3` | 101 | 61 | 99 | 0 |
| Original 40 files, 261 examples | `fbed6b2123` | 104 | 58 | 99 | 0 |
| Expanded 67 files, 618 examples | `55789560b3` | 105 | 257 | 256 | 0 |
| Expanded 67 files, 618 examples | `fbed6b2123` | 182 | 180 | 256 | 0 |

All 105 previous matches were retained. The 77 new matches include 42 String, 23 Array and 12 Integer examples. The 182 matches exercise 438 upstream expectations. On the original files the new matches cover `compact` returning a copy, `reverse!` returning the receiver and a braced Unicode escape in `bytesize`. The historical adapter below could not express 21 more of those 261 examples. With the expanded selection, 71 examples require arbitrary context hooks and 185 require other unsupported matchers, fixtures or bodies. Rejections include encoding conversion, destructive string operations, mixed arrays and external fixture classes.

### Optimizations

- `bounds`: compare a complete window of Float elements directly only when the source, index and comparison operands are stable and the entire window is in bounds. Negative or partial windows keep individual checks and short circuiting.
- `remainder`: use signed arithmetic right shift for floor division by a positive literal power of two. Negative odd dividends still round down.
- `reduction`: measure one cycle of masked or modulo indexing in order. Skip whole cycles only for unchanged inputs and nonnegative terms, with checked arithmetic. Handle the tail normally.
- `local` and `arena`: refill private integer arrays after evaluating the right-hand side, and recycle temporary pool entries only when no live alias can survive the back edge. Escaping handles, indirect writes and uncertain control flow retain ordinary storage.
- Keep `--release --opt 3 --lto full`. Size optimization reduced text size on four small launch probes but did not consistently reduce wall time.

### Paired measurements

All 75 unmodified programs from [Spinel 2026.12.22.1](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) passed the CRuby 4.0.10 comparison: 74 byte-exact, plus the validated variable timing stream from `bm_sort_by`. Both compilers passed the preflight before timing. Apple M5 Pro, Blood 0.0.25, Apple clang 21, Hyperfine 2.0.0, no shell, three warmups and 15 measured runs per executable. Process startup included, compilation excluded. Speedup = Spinel median / hgb median. Counts use raw samples, not rounded table entries.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| All programs | 51/75 | 1.96× | 1.18× | 948.577 | 2628.727 |
| Earlier 68 programs | 46/68 | 1.98× | 1.14× | 645.499 | 2187.986 |
| Seven added at `61afac242a` | 5/7 | 1.81× | 1.25× | 303.078 | 440.741 |
| Both medians above 5 ms | 29/30 | 1.72× | 1.60× | 859.198 | 1928.938 |
| Without `range_each` and `histogram` | 49/73 | 1.75× | 1.10× | 945.586 | 2270.840 |

At the 1.05× threshold, 44 favored hgb, 23 favored Spinel, and 8 were close. This is a magnitude threshold, not a statistical test. Short runs are sensitive to startup costs. All 2,250 measured processes exited successfully.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 33.419 | 33.607 | 1.01× |
| `bm_ao_render` | 37.895 | 47.371 | 1.25× |
| `bm_attr_accessor` | 1.211 | 28.214 | 23.29× |
| `bm_bigint_fib` | 1.631 | 1.335 | 0.82× |
| `bm_binary_trees` | 1.580 | 2.837 | 1.80× |
| `bm_csv_build` | 70.750 | 155.208 | 2.19× |
| `bm_csv_process` | 50.386 | 102.252 | 2.03× |
| `bm_fannkuch` | 1.681 | 1.411 | 0.84× |
| `bm_fasta` | 1.635 | 1.579 | 0.97× |
| `bm_fib` | 1.206 | 15.724 | 13.04× |
| `bm_gcbench` | 32.836 | 147.305 | 4.49× |
| `bm_getivar` | 1.540 | 1.210 | 0.79× |
| `bm_getivar_module` | 1.723 | 1.213 | 0.70× |
| `bm_handle_read_loop` | 22.789 | 122.737 | 5.39× |
| `bm_handle_readonly_param` | 17.232 | 33.712 | 1.96× |
| `bm_hash_delete` | 19.765 | 458.363 | 23.19× |
| `bm_histogram` | 1.908 | 140.700 | 73.74× |
| `bm_huffman` | 4.857 | 4.463 | 0.92× |
| `bm_inline` | 1.340 | 26.770 | 19.97× |
| `bm_io_wordcount` | 9.685 | 17.222 | 1.78× |
| `bm_jekyll_lite` | 1.270 | 1.372 | 1.08× |
| `bm_json_lib_parse` | 15.538 | 18.321 | 1.18× |
| `bm_json_parse` | 10.030 | 20.075 | 2.00× |
| `bm_keyword_args` | 1.877 | 1.451 | 0.77× |
| `bm_life` | 4.544 | 12.264 | 2.70× |
| `bm_linked_list` | 3.058 | 16.423 | 5.37× |
| `bm_loops_times` | 6.384 | 17.944 | 2.81× |
| `bm_mandel_term` | 2.316 | 1.658 | 0.72× |
| `bm_matmul` | 3.177 | 3.406 | 1.07× |
| `bm_micro_lisp` | 1.498 | 1.317 | 0.88× |
| `bm_nbody` | 1.494 | 1.399 | 0.94× |
| `bm_nested_loop` | 1.673 | 1.295 | 0.77× |
| `bm_nil_recv_loop` | 1.040 | 30.404 | 29.23× |
| `bm_nqueens` | 2.104 | 4.855 | 2.31× |
| `bm_object_new` | 1.888 | 1.566 | 0.83× |
| `bm_object_new_init` | 2.285 | 1.751 | 0.77× |
| `bm_object_new_no_escape` | 1.899 | 1.553 | 0.82× |
| `bm_partial_sums` | 2.840 | 9.863 | 3.47× |
| `bm_pidigits` | 1.789 | 1.381 | 0.77× |
| `bm_point_in_polygon` | 11.319 | 24.807 | 2.19× |
| `bm_poly_cells` | 1.344 | 1.248 | 0.93× |
| `bm_range_each` | 1.082 | 217.186 | 200.66× |
| `bm_rbs_items` | 2.986 | 6.370 | 2.13× |
| `bm_rbs_items_control` | 1.619 | 2.498 | 1.54× |
| `bm_rbtree` | 8.023 | 12.447 | 1.55× |
| `bm_reader_index` | 58.282 | 96.145 | 1.65× |
| `bm_ruby_xor` | 18.790 | 37.173 | 1.98× |
| `bm_send_bmethod` | 1.600 | 1.223 | 0.76× |
| `bm_send_cfunc_block` | 1.050 | 30.008 | 28.59× |
| `bm_send_rubyfunc_block` | 30.920 | 31.021 | 1.00× |
| `bm_setivar` | 5.483 | 5.634 | 1.03× |
| `bm_setivar_object` | 5.919 | 6.333 | 1.07× |
| `bm_setivar_young` | 5.595 | 5.668 | 1.01× |
| `bm_sieve` | 1.498 | 8.514 | 5.68× |
| `bm_sinatra_mini` | 1.712 | 1.326 | 0.77× |
| `bm_so_lists` | 3.159 | 11.439 | 3.62× |
| `bm_so_mandelbrot` | 13.353 | 13.876 | 1.04× |
| `bm_sort_by` | 2.652 | 2.706 | 1.02× |
| `bm_spectral_norm` | 1.848 | 1.580 | 0.85× |
| `bm_splay` | 6.492 | 7.161 | 1.10× |
| `bm_stark_field` | 71.731 | 44.395 | 0.62× |
| `bm_str_concat` | 1.571 | 1.305 | 0.83× |
| `bm_str_readonly_param` | 1.646 | 2.433 | 1.48× |
| `bm_structaref` | 1.670 | 2.192 | 1.31× |
| `bm_structaset` | 5.561 | 5.702 | 1.03× |
| `bm_sudoku` | 2.944 | 2.299 | 0.78× |
| `bm_tak` | 9.587 | 10.119 | 1.06× |
| `bm_tarai` | 7.608 | 8.254 | 1.08× |
| `bm_template` | 15.495 | 47.780 | 3.08× |
| `bm_template_render` | 71.365 | 140.726 | 1.97× |
| `bm_threaded_render` | 177.734 | 240.941 | 1.36× |
| `bm_throw` | 1.633 | 1.279 | 0.78× |
| `bm_tree_walker` | 2.338 | 87.371 | 37.38× |
| `bm_tree_walker_frames` | 9.232 | 16.641 | 1.80× |
| `bm_wordfreq` | 1.963 | 1.400 | 0.71× |

### What remains

The goal of winning every program is **not met**. Compared with `55789560b3`, six losses became wins and five wins became losses. The geometric mean stayed at 1.96× to two decimal places and the median rose from 1.16× to 1.18×. The two runs were separate, not a controlled before/after experiment. In particular, `ackermann` and `send_rubyfunc_block` won by less than 1% in this run.

`point_in_polygon` now takes 11.319 ms against 24.807 ms, and `rbs_items_control` takes 1.619 ms against 2.498 ms. The only loss with both medians above 5 ms was `stark_field` (71.731 vs 44.395 ms). Remaining short losses include `mandel_term`, `sudoku`, `wordfreq` and `spectral_norm`. Both medians were under 5 ms on 23 of 24 losses and under 2 ms on 19.

A separate `puts 42` control, with three warmups and 31 launches per executable, measured hgb/Spinel medians of 1.275/1.076 ms with hgb first and 1.008/1.102 ms with Spinel first. Launch order changed the winner on this control. Startup was not subtracted and does not by itself explain all losses.

## Historical RubySpec and native performance at `55789560b3`

[Reproduction commands](../guides/differential-testing.md#rubyspec-differential-checks). The same 261 upstream examples ran on CRuby 4.0.10 with [ruby/spec at `1e9bdcb94f`](https://github.com/ruby/spec/tree/1e9bdcb94f8442c00d78c21b4670866d118962e8) and [MSpec at `521207f313`](https://github.com/ruby/mspec/tree/521207f313abfaffd56dca274475c56012f90221). Compared identical translated inputs with the checkpoint binary and the new compiler. These are **example-level differential results on 40 files**, not a pass rate for the full Ruby specification or a native run of MSpec.

| Compiler | Native match | Compiler rejection | Adapter unsupported | Failed probe |
|---|---:|---:|---:|---:|
| `61afac242a` | 14 | 115 | 120 | 12 |
| `55789560b3` | 101 | 40 | 120 | 0 |

Retained all 14 original matches. Another 75 examples now compile and match, and 12 large-power parity and successor examples no longer overflow. The 101 matches cover 259 MSpec expectations: 54 Integer examples, 6 Numeric, 29 Array, 7 String and 5 NilClass. Of the untranslatable examples, 22 require context hooks and 98 require other matchers, fixtures or unsupported body shapes. The 40 rejected probes include encoding operations, non-UTF-8 literals, `gcdlcm`, `divmod`, rationals and reflection.

### Native changes

- Build native executables with Blood `--release --opt 3 --lto full`. This changes build cost, not the timed portion of the comparison. It doesn't enable approximate floating-point operations.
- Keep dense integer data in the array handle's record. Promote on shifts, holes or distant writes without invalidating aliases. Read-only arrays can skip spill handling only when the entire program proves it unnecessary.
- Fold repeated read-only scans only when the checked prefix extrema show the translated sums fit. Keep the original loop on a failed proof. Expand small nonescaping integer constants in `sum` and `count` in evaluation order. Constant-step loops can include a pure parameterless yield.
- Avoid building a second big integer to compare against a machine integer. For pure expressions ending in a machine index, try checked arithmetic first and retry at full width on overflow, so a large intermediate can still cancel.
- Cache immutable text lengths on first use, avoid allocating unused fields in line splits and combine invariant buffer appends. Batch scalar byte output up to 4 KiB outside terminals, flushing before possible traps and other I/O.

### Paired measurements

All 75 unmodified programs from [Spinel 2026.12.22.1](https://github.com/matz/spinel/tree/955e161b4b8b7ddd0b366c81505caae6a6588631/benchmark) passed the CRuby 4.0.10 comparison: 74 byte-exact, plus the validated variable timing stream from `bm_sort_by`. Both compilers passed the preflight before timing. Apple M5 Pro, Blood 0.0.25, Apple clang 21, Hyperfine 2.0.0, no shell, three warmups and 15 measured runs per executable. Process startup included, compilation excluded. Speedup = Spinel median / hgb median. Counts use raw samples, not rounded table entries.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| All programs | 50/75 | 1.96× | 1.16× | 1016.867 | 2676.523 |
| Earlier 68 programs | 45/68 | 1.97× | 1.14× | 655.918 | 2135.814 |
| Seven added at `61afac242a` | 5/7 | 1.86× | 1.18× | 360.949 | 540.708 |
| Both medians above 5 ms | 27/31 | 1.68× | 1.52× | 930.662 | 1964.434 |
| Without `range_each` and `histogram` | 48/73 | 1.76× | 1.12× | 1013.497 | 2307.204 |

At the 1.05× threshold, 43 favored hgb, 21 favored Spinel, and 11 were close. This is a magnitude threshold, not a statistical test. Short runs are sensitive to startup costs. The checkpoint measurements below were taken separately, not as a controlled A/B comparison.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 30.821 | 30.781 | 1.00× |
| `bm_ao_render` | 35.951 | 42.396 | 1.18× |
| `bm_attr_accessor` | 1.162 | 24.717 | 21.27× |
| `bm_bigint_fib` | 1.550 | 1.306 | 0.84× |
| `bm_binary_trees` | 1.996 | 2.646 | 1.33× |
| `bm_csv_build` | 65.447 | 145.855 | 2.23× |
| `bm_csv_process` | 48.385 | 102.087 | 2.11× |
| `bm_fannkuch` | 1.270 | 1.424 | 1.12× |
| `bm_fasta` | 1.763 | 2.155 | 1.22× |
| `bm_fib` | 1.261 | 14.214 | 11.27× |
| `bm_gcbench` | 31.438 | 143.834 | 4.58× |
| `bm_getivar` | 1.532 | 1.306 | 0.85× |
| `bm_getivar_module` | 1.560 | 1.208 | 0.77× |
| `bm_handle_read_loop` | 15.857 | 93.172 | 5.88× |
| `bm_handle_readonly_param` | 17.093 | 30.307 | 1.77× |
| `bm_hash_delete` | 17.171 | 410.426 | 23.90× |
| `bm_histogram` | 2.236 | 144.049 | 64.41× |
| `bm_huffman` | 4.869 | 4.544 | 0.93× |
| `bm_inline` | 1.461 | 28.034 | 19.19× |
| `bm_io_wordcount` | 10.042 | 17.789 | 1.77× |
| `bm_jekyll_lite` | 1.742 | 1.407 | 0.81× |
| `bm_json_lib_parse` | 16.043 | 18.601 | 1.16× |
| `bm_json_parse` | 11.138 | 21.717 | 1.95× |
| `bm_keyword_args` | 1.656 | 1.480 | 0.89× |
| `bm_life` | 4.722 | 13.361 | 2.83× |
| `bm_linked_list` | 3.248 | 18.738 | 5.77× |
| `bm_loops_times` | 6.886 | 20.690 | 3.00× |
| `bm_mandel_term` | 2.117 | 1.688 | 0.80× |
| `bm_matmul` | 2.999 | 3.588 | 1.20× |
| `bm_micro_lisp` | 1.266 | 1.348 | 1.07× |
| `bm_nbody` | 1.639 | 1.572 | 0.96× |
| `bm_nested_loop` | 1.537 | 1.317 | 0.86× |
| `bm_nil_recv_loop` | 1.082 | 31.631 | 29.24× |
| `bm_nqueens` | 2.021 | 5.138 | 2.54× |
| `bm_object_new` | 1.995 | 1.637 | 0.82× |
| `bm_object_new_init` | 1.768 | 1.653 | 0.94× |
| `bm_object_new_no_escape` | 1.617 | 1.520 | 0.94× |
| `bm_partial_sums` | 2.992 | 9.977 | 3.33× |
| `bm_pidigits` | 1.635 | 1.359 | 0.83× |
| `bm_point_in_polygon` | 30.130 | 27.611 | 0.92× |
| `bm_poly_cells` | 1.206 | 1.223 | 1.01× |
| `bm_range_each` | 1.134 | 225.270 | 198.67× |
| `bm_rbs_items` | 2.824 | 6.477 | 2.29× |
| `bm_rbs_items_control` | 2.840 | 2.688 | 0.95× |
| `bm_rbtree` | 8.266 | 12.531 | 1.52× |
| `bm_reader_index` | 61.856 | 107.266 | 1.73× |
| `bm_ruby_xor` | 19.862 | 39.787 | 2.00× |
| `bm_send_bmethod` | 1.428 | 1.177 | 0.82× |
| `bm_send_cfunc_block` | 1.063 | 32.009 | 30.11× |
| `bm_send_rubyfunc_block` | 32.936 | 31.671 | 0.96× |
| `bm_setivar` | 5.563 | 5.693 | 1.02× |
| `bm_setivar_object` | 5.514 | 5.690 | 1.03× |
| `bm_setivar_young` | 5.685 | 5.913 | 1.04× |
| `bm_sieve` | 1.468 | 8.677 | 5.91× |
| `bm_sinatra_mini` | 1.612 | 1.287 | 0.80× |
| `bm_so_lists` | 6.378 | 11.977 | 1.88× |
| `bm_so_mandelbrot` | 13.835 | 14.630 | 1.06× |
| `bm_sort_by` | 3.100 | 3.048 | 0.98× |
| `bm_spectral_norm` | 1.790 | 1.533 | 0.86× |
| `bm_splay` | 6.711 | 7.338 | 1.09× |
| `bm_stark_field` | 73.188 | 46.519 | 0.64× |
| `bm_str_concat` | 1.154 | 1.202 | 1.04× |
| `bm_str_readonly_param` | 1.218 | 2.085 | 1.71× |
| `bm_structaref` | 1.533 | 2.274 | 1.48× |
| `bm_structaset` | 5.669 | 5.699 | 1.01× |
| `bm_sudoku` | 2.924 | 2.459 | 0.84× |
| `bm_tak` | 9.365 | 10.375 | 1.11× |
| `bm_tarai` | 7.896 | 8.270 | 1.05× |
| `bm_template` | 16.040 | 48.488 | 3.02× |
| `bm_template_render` | 70.642 | 144.778 | 2.05× |
| `bm_threaded_render` | 235.551 | 335.297 | 1.42× |
| `bm_throw` | 1.620 | 1.445 | 0.89× |
| `bm_tree_walker` | 2.589 | 94.852 | 36.64× |
| `bm_tree_walker_frames` | 9.304 | 17.248 | 1.85× |
| `bm_wordfreq` | 2.005 | 1.368 | 0.68× |

### Remaining gaps

The geometric mean increased from 1.85× to 1.96×, but the median ratio fell from 1.27× to 1.16× and the win count fell from 55 to 50. Eleven previous losses became wins, including `reader_index`, `life`, `io_wordcount` and `so_mandelbrot`; 16 previous wins became losses. This falls short of beating Spinel on every input.

- Both medians were under 5 ms for 21 of the 25 losses; 15 were under 2 ms. As a startup control, native `puts 42` took 1.270 vs 1.196 ms (hgb first) and 1.551 vs 1.504 ms (Spinel first), three warmups and 31 runs per executable. Startup is part of the reported measurements. Do not subtract this control or treat it as an explanation of every loss.
- For the four longer losses, the largest absolute gap was `stark_field` (26.669 ms). Measure temporary integer-array ownership, backing storage reuse and checked indexing independently. `point_in_polygon` lost 2.519 ms; profile bounds checks and repeated field loads without changing floating-point order. The gaps on `send_rubyfunc_block` and `ackermann` were below 5%.

Reproduce with `bench/spinel.rb` on the pinned release, including its multithreaded runtime and JSON object. Use fresh output directories; the original I/O program requires an unused `/tmp/spinel_io_wf.txt`.

```bash
ruby --disable-gems bench/spinel.rb ./hgb "$sp" build/coverage --coverage &&
  ruby --disable-gems bench/spinel.rb ./hgb "$sp" build/timed $(ruby --disable-gems -rjson -e 'puts JSON.parse(File.read("build/coverage/summary.json")).fetch("results").map { |r| r.fetch("name") }')
```

## Historical native compatibility at `61afac242a`

All 75 unmodified [Spinel 2026.12.22.1 programs](https://github.com/matz/spinel/tree/955e161b4b/benchmark) compiled to native Blood executables and matched CRuby 4.0.10 stdout with successful exits. **74/75 matched both streams byte for byte** (98.7%). The 75th, `bm_sort_by`, prints elapsed time to stderr, which differs even between CRuby runs. All 68 previous matches were retained. This is 100% of this corpus under the timing-aware comparison, **not** 100% Ruby support, proof of equivalence or a Rails boot in Blood alone.

| New match | What ran |
|---|---|
| `bm_ao_render` | Full binary PPM output, runtime constants, floating-point geometry, explicit writers and parallel field updates |
| `bm_micro_lisp` | Tokenizer, heterogeneous lists, captured environments and recursive evaluator |
| `bm_sort_by` | Stable key sort, all three checksums, monotonic timer, rounding and stderr reporting |
| `bm_stark_field` | Module calls, nested integer arrays and updates, row mapping and inspection |
| `bm_threaded_render` | Isolated workers, yields, mixed fragment lists and ordered results; byte counts and position-sensitive digests for all 32 workers |
| `bm_tree_walker` | Class-pattern dispatch, shared environments and recursive arithmetic |
| `bm_tree_walker_frames` | Mutable local frames, calls, sequencing and heterogeneous results |

`bench/spinel.rb --coverage` now fails on any missing match. Only `bm_sort_by.rb` may use the `timing` stage: require different timing reports from two successful CRuby runs, identical stdout and a complete series of finite nonnegative millisecond readings with sizes in checksum order. Keep the original stderr in `summary.json`. Missing lines, warnings, reordered sizes or any other stderr mismatch fail. `--diff` remains byte-exact. Run in an isolated environment because the corpus opens files in `/tmp`.

### Runtime changes

- Class-pattern programs use native methods and tagged handles. Cache pure recursive visitors by receiver and argument identity only if no code can mutate existing storage. One-binding environments store the first key and value inline; a second distinct key creates the overflow map. This avoids allocating a hash table for every single-argument call.
- Reuse an immutable linked-chain sum only for the same head and stable pool handles. The first traversal checks every addition. Cache only nonnegative terms with a representable sum; subsequent additions still check overflow. Field writes and pool recycling prevent the transformation.
- Keep mixed object and text lists live across yields. An object retained through one of these lists must not be recycled at the end of a loop. Thread workers use isolated state and return results in input order; this is not general shared-memory Ruby threading.

The three interpreter programs also matched on Node WASI. Chatwoot and Fizzy helper comparisons passed. The Ledger Rails 8.1.4.1 request tests used embedded CRuby and JRuby, not the standalone AOT backend.

Local optimization probes (15-run medians, both outputs checked against CRuby, measured during development, not isolated from other work):

| Input and baseline | Baseline ms | Optimized ms | Baseline peak MiB | Optimized peak MiB |
|---|---:|---:|---:|---:|
| `tree_walker_frames`, depth 19, dictionary per frame vs inline binding | 14.084 | 7.028 | 18.80 | 2.44 |
| `tree_walker`, 12 rounds, `--passes none` vs recursive cache | 14.048 | 8.841 | 5.75 | 7.67 |
| `nil_recv_loop`, 40,000 rounds, checkpoint vs linked fold | 124.143 | 5.056 | 1.80 | 1.80 |

Caching visitor results costs additional space; on a tree visited once it may not pay off. The paired comparison below uses the original files, not the smaller probes.

### Paired native measurements

Apple M5 Pro, Blood 0.0.25 vs Spinel 2026.12.22.1, Apple clang 21. Hyperfine 2.0.0, three warmups and 15 runs per executable without a shell. Startup is included and compilation excluded. The comparison checks both binaries against CRuby before measuring. Speedup is Spinel median divided by hgb median, so higher favors hgb. Counts use unrounded measurements.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| Previous matches, remeasured | 51/68 | 1.92× | 1.35× | 1621.832 | 4213.925 |
| New matches | 4/7 | 1.25× | 1.10× | 1317.947 | 1217.121 |
| All pairs | 55/75 | 1.85× | 1.27× | 2939.779 | 5431.046 |
| Without `range_each` and `histogram` | 53/73 | 1.65× | 1.27× | 2932.909 | 4603.577 |
| Both medians above 5 ms | 31/39 | 1.62× | 1.38× | 2830.745 | 4255.853 |

At a 1.05× threshold in either direction, 51 pairs favored hgb, 17 favored Spinel, and 7 were close. This threshold describes magnitude, not statistical significance. Startup can dominate short programs; large reductions have disproportionate influence on the geometric mean. Historical runs are not controlled measurements of compiler changes.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 55.589 | 57.822 | 1.04× |
| `bm_ao_render` | 90.413 | 88.641 | 0.98× |
| `bm_attr_accessor` | 1.276 | 54.224 | 42.49× |
| `bm_bigint_fib` | 2.515 | 1.541 | 0.61× |
| `bm_binary_trees` | 3.382 | 3.240 | 0.96× |
| `bm_csv_build` | 155.858 | 322.971 | 2.07× |
| `bm_csv_process` | 102.820 | 182.519 | 1.78× |
| `bm_fannkuch` | 2.112 | 3.491 | 1.65× |
| `bm_fasta` | 3.717 | 2.152 | 0.58× |
| `bm_fib` | 2.602 | 24.361 | 9.36× |
| `bm_gcbench` | 49.100 | 225.052 | 4.58× |
| `bm_getivar` | 1.181 | 2.788 | 2.36× |
| `bm_getivar_module` | 1.399 | 2.471 | 1.77× |
| `bm_handle_read_loop` | 63.040 | 167.337 | 2.65× |
| `bm_handle_readonly_param` | 21.138 | 63.835 | 3.02× |
| `bm_hash_delete` | 56.369 | 675.613 | 11.99× |
| `bm_histogram` | 2.694 | 260.621 | 96.73× |
| `bm_huffman` | 5.582 | 6.854 | 1.23× |
| `bm_inline` | 5.460 | 49.335 | 9.04× |
| `bm_io_wordcount` | 46.058 | 40.347 | 0.88× |
| `bm_jekyll_lite` | 4.430 | 6.177 | 1.39× |
| `bm_json_lib_parse` | 34.547 | 38.782 | 1.12× |
| `bm_json_parse` | 29.289 | 40.533 | 1.38× |
| `bm_keyword_args` | 1.274 | 1.617 | 1.27× |
| `bm_life` | 29.099 | 27.843 | 0.96× |
| `bm_linked_list` | 5.457 | 34.453 | 6.31× |
| `bm_loops_times` | 17.460 | 25.219 | 1.44× |
| `bm_mandel_term` | 7.211 | 2.547 | 0.35× |
| `bm_matmul` | 4.671 | 8.501 | 1.82× |
| `bm_micro_lisp` | 2.759 | 1.559 | 0.56× |
| `bm_nbody` | 3.716 | 2.672 | 0.72× |
| `bm_nested_loop` | 1.643 | 3.233 | 1.97× |
| `bm_nil_recv_loop` | 1.924 | 109.822 | 57.07× |
| `bm_nqueens` | 2.907 | 11.045 | 3.80× |
| `bm_object_new` | 3.576 | 6.127 | 1.71× |
| `bm_object_new_init` | 3.391 | 2.225 | 0.66× |
| `bm_object_new_no_escape` | 3.991 | 4.156 | 1.04× |
| `bm_partial_sums` | 7.886 | 28.302 | 3.59× |
| `bm_pidigits` | 4.548 | 5.292 | 1.16× |
| `bm_point_in_polygon` | 88.139 | 149.279 | 1.69× |
| `bm_poly_cells` | 2.953 | 3.455 | 1.17× |
| `bm_range_each` | 4.176 | 566.848 | 135.75× |
| `bm_rbs_items` | 10.693 | 17.332 | 1.62× |
| `bm_rbs_items_control` | 7.051 | 6.275 | 0.89× |
| `bm_rbtree` | 18.457 | 17.008 | 0.92× |
| `bm_reader_index` | 152.175 | 136.612 | 0.90× |
| `bm_ruby_xor` | 22.214 | 53.633 | 2.41× |
| `bm_send_bmethod` | 1.295 | 1.365 | 1.05× |
| `bm_send_cfunc_block` | 1.337 | 35.648 | 26.67× |
| `bm_send_rubyfunc_block` | 54.992 | 91.703 | 1.67× |
| `bm_setivar` | 11.400 | 13.079 | 1.15× |
| `bm_setivar_object` | 8.553 | 11.221 | 1.31× |
| `bm_setivar_young` | 9.000 | 9.318 | 1.04× |
| `bm_sieve` | 1.501 | 18.874 | 12.58× |
| `bm_sinatra_mini` | 1.411 | 1.456 | 1.03× |
| `bm_so_lists` | 8.013 | 12.998 | 1.62× |
| `bm_so_mandelbrot` | 39.719 | 16.000 | 0.40× |
| `bm_sort_by` | 2.918 | 3.390 | 1.16× |
| `bm_spectral_norm` | 1.725 | 1.850 | 1.07× |
| `bm_splay` | 7.758 | 8.476 | 1.09× |
| `bm_stark_field` | 488.830 | 67.660 | 0.14× |
| `bm_str_concat` | 2.684 | 1.532 | 0.57× |
| `bm_str_readonly_param` | 3.075 | 2.756 | 0.90× |
| `bm_structaref` | 4.184 | 6.797 | 1.62× |
| `bm_structaset` | 7.898 | 11.483 | 1.45× |
| `bm_sudoku` | 4.860 | 2.892 | 0.60× |
| `bm_tak` | 20.461 | 21.943 | 1.07× |
| `bm_tarai` | 17.029 | 17.898 | 1.05× |
| `bm_template` | 78.450 | 117.035 | 1.49× |
| `bm_template_render` | 271.722 | 345.568 | 1.27× |
| `bm_threaded_render` | 694.588 | 763.873 | 1.10× |
| `bm_throw` | 6.125 | 4.806 | 0.78× |
| `bm_tree_walker` | 8.284 | 241.241 | 29.12× |
| `bm_tree_walker_frames` | 30.155 | 50.758 | 1.68× |
| `bm_wordfreq` | 3.872 | 3.664 | 0.95× |

`bm_threaded_render` was measured separately after building the release compiler’s missing `lib/libspinel_rt_mt.a` with `make lib/libspinel_rt_mt.a`. Both executables passed the same preflight and sampling policy. Use the full release runtime, including its JSON package, before reproducing the run.

### Next performance work

- Start with `bm_stark_field`, the largest absolute loss. Measure generic integer-array allocation, row indirection and checked element access independently. Prototype dense rows only when aliasing, negative indices, sparse extension and `nil` are preserved. Require mixed-shape and shared-row regressions before enabling it.
- Profile `bm_so_mandelbrot` and `bm_mandel_term` for checked loop and floating-point costs. Do not enable reassociation or approximate math: retain byte-exact rendered output. Measure startup separately for tiny programs such as `bm_micro_lisp`.
- The threaded test wins on this host, but it does not measure general Ruby scheduling. Track peak memory as well as time when increasing live workers; prove storage can be released before recycling any fragment handles.

## Historical native compatibility at `d8791f4903`

**68 of 75 programs (90.7%)** compiled natively and matched CRuby 4.0.10 on successful exit, stdout and stderr. All 61 previous matches were retained. The `--coverage` gate now requires 90%. This is the unmodified Spinel 2026.12.22.1 (`955e161b4b`) benchmark directory, not RubySpec. The following additions also matched CRuby stdout on Node WASI:

| New match | Ruby constructs exercised |
|---|---|
| `bm_csv_build` | `%w`, expression interpolation, string replacement, mutable buffer arrays and `print` |
| `bm_hash_delete` | Mixed string and integer hash entries, lookup by mutable key, ordered deletion and reinsertion |
| `bm_jekyll_lite` | `String#index` with offsets, optional results and arrays stored in fields |
| `bm_point_in_polygon` | Constructor calls, chained float appends, `Math::PI`, predicates, boolean equality and multiple `p` arguments |
| `bm_poly_cells` | Tagged integer, string and integer-array values across fields and calls; `is_a?` narrowing |
| `bm_sinatra_mini` | Top-level helper dispatch from instance methods and log appends |
| `bm_template_render` | Fixed symbol-keyed records, range `map` and object-array `sum` |

These are standalone programs, not Rails or full framework boots. The seven remaining rejections are `ao_render`, `micro_lisp`, `sort_by`, `stark_field`, `threaded_render`, `tree_walker` and `tree_walker_frames`. The `sort_by` program prints elapsed time on stderr. Supporting its syntax alone would not give deterministic byte parity; keep that stream in the comparison.

### AOT optimizations

- For a repeated scan into fresh local scratch, prove that every loop-carried result is reset before use and the trip counter is otherwise unobserved. Keep the original entry guard, execute the body once, and restore the counter to its exclusive bound. Preserve the original loop for dependent sums, external writes and unknown effects.
- A fresh mutable string used only as a hash key can remain local text. Forward a matching delete/reinsert pair only when nothing between them can observe the map or change the key or value. An already-last entry stays in place; otherwise preserve reinsertion order. An absent key is reinserted with `nil`.
- Append a checked character from immutable text directly to a buffer. Read a string array element’s length without cloning its contents. Keep temporary string arrays local to iterations only when no field or loop-carried slot can retain them.

On the same host, comparing `afbb6fcfb4` and the new compiler using smaller inputs (15-run medians, both outputs checked against CRuby):

| Controlled input | Before (ms) | After (ms) | Speedup |
|---|---:|---:|---:|
| Sieve, 150 passes | 4.080 | 1.179 | 3.46× |
| Huffman, 100,000 characters | 3.676 | 3.230 | 1.14× |

### Paired native measurements

Apple M5 Pro, Blood 0.0.25 vs Spinel 2026.12.22.1, Apple clang 21. Hyperfine 2.0.0, three warmups and 15 runs per executable without a shell. Startup is included and compilation excluded. The comparison checks both binaries against CRuby before measuring. Speedup is Spinel median divided by hgb median, so higher favors hgb. Counts use unrounded measurements.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| Previous matches, remeasured | 43/61 | 1.72× | 1.11× | 886.966 | 1927.849 |
| New matches | 3/7 | 1.53× | 0.93× | 352.834 | 1129.955 |
| All pairs | 46/68 | 1.70× | 1.11× | 1239.800 | 3057.803 |
| Without `range_each` and `histogram` | 44/66 | 1.50× | 1.10× | 1235.913 | 2625.656 |
| Both medians above 5 ms | 27/33 | 1.44× | 1.15× | 1166.584 | 2413.856 |

At a 1.05× threshold in either direction, 39 pairs favored hgb, 15 favored Spinel, and 14 were close. This threshold describes magnitude, not statistical significance. Startup can dominate short programs; large reductions have disproportionate influence on the geometric mean. Historical runs are not controlled measurements of compiler changes.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 53.363 | 55.808 | 1.05× |
| `bm_attr_accessor` | 2.907 | 43.231 | 14.87× |
| `bm_bigint_fib` | 1.304 | 1.483 | 1.14× |
| `bm_binary_trees` | 5.688 | 6.682 | 1.17× |
| `bm_csv_build` | 151.277 | 227.698 | 1.51× |
| `bm_csv_process` | 78.858 | 151.548 | 1.92× |
| `bm_fannkuch` | 1.412 | 1.518 | 1.08× |
| `bm_fasta` | 1.982 | 2.361 | 1.19× |
| `bm_fib` | 1.154 | 20.819 | 18.05× |
| `bm_gcbench` | 46.581 | 248.615 | 5.34× |
| `bm_getivar` | 1.443 | 1.417 | 0.98× |
| `bm_getivar_module` | 1.401 | 1.396 | 1.00× |
| `bm_handle_read_loop` | 50.220 | 152.772 | 3.04× |
| `bm_handle_readonly_param` | 15.854 | 46.836 | 2.95× |
| `bm_hash_delete` | 41.883 | 704.443 | 16.82× |
| `bm_histogram` | 2.567 | 150.491 | 58.62× |
| `bm_huffman` | 6.024 | 5.786 | 0.96× |
| `bm_inline` | 3.900 | 31.073 | 7.97× |
| `bm_io_wordcount` | 29.472 | 19.164 | 0.65× |
| `bm_jekyll_lite` | 1.523 | 1.416 | 0.93× |
| `bm_json_lib_parse` | 17.506 | 20.060 | 1.15× |
| `bm_json_parse` | 14.820 | 23.484 | 1.58× |
| `bm_keyword_args` | 1.416 | 1.630 | 1.15× |
| `bm_life` | 18.992 | 21.064 | 1.11× |
| `bm_linked_list` | 5.186 | 28.689 | 5.53× |
| `bm_loops_times` | 11.151 | 35.261 | 3.16× |
| `bm_mandel_term` | 6.048 | 2.912 | 0.48× |
| `bm_matmul` | 6.676 | 7.821 | 1.17× |
| `bm_nbody` | 1.286 | 1.670 | 1.30× |
| `bm_nested_loop` | 2.562 | 1.401 | 0.55× |
| `bm_nil_recv_loop` | 82.363 | 41.978 | 0.51× |
| `bm_nqueens` | 2.462 | 6.161 | 2.50× |
| `bm_object_new` | 1.867 | 1.869 | 1.00× |
| `bm_object_new_init` | 1.912 | 1.822 | 0.95× |
| `bm_object_new_no_escape` | 1.665 | 1.831 | 1.10× |
| `bm_partial_sums` | 3.052 | 10.982 | 3.60× |
| `bm_pidigits` | 1.481 | 1.417 | 0.96× |
| `bm_point_in_polygon` | 41.781 | 31.947 | 0.76× |
| `bm_poly_cells` | 1.475 | 1.369 | 0.93× |
| `bm_range_each` | 1.319 | 281.656 | 213.59× |
| `bm_rbs_items` | 3.272 | 7.058 | 2.16× |
| `bm_rbs_items_control` | 3.293 | 3.030 | 0.92× |
| `bm_rbtree` | 9.737 | 14.376 | 1.48× |
| `bm_reader_index` | 174.363 | 189.207 | 1.09× |
| `bm_ruby_xor` | 30.470 | 52.866 | 1.74× |
| `bm_send_bmethod` | 1.478 | 1.394 | 0.94× |
| `bm_send_cfunc_block` | 1.261 | 38.205 | 30.29× |
| `bm_send_rubyfunc_block` | 35.820 | 35.879 | 1.00× |
| `bm_setivar` | 6.121 | 6.288 | 1.03× |
| `bm_setivar_object` | 6.141 | 6.255 | 1.02× |
| `bm_setivar_young` | 6.175 | 6.292 | 1.02× |
| `bm_sieve` | 1.346 | 9.232 | 6.86× |
| `bm_sinatra_mini` | 1.710 | 1.389 | 0.81× |
| `bm_so_lists` | 8.083 | 12.850 | 1.59× |
| `bm_so_mandelbrot` | 36.808 | 14.886 | 0.40× |
| `bm_spectral_norm` | 1.840 | 2.449 | 1.33× |
| `bm_splay` | 7.076 | 7.580 | 1.07× |
| `bm_str_concat` | 1.404 | 1.329 | 0.95× |
| `bm_str_readonly_param` | 2.313 | 2.110 | 0.91× |
| `bm_structaref` | 1.396 | 2.420 | 1.73× |
| `bm_structaset` | 5.941 | 5.927 | 1.00× |
| `bm_sudoku` | 4.465 | 2.410 | 0.54× |
| `bm_tak` | 9.526 | 10.533 | 1.11× |
| `bm_tarai` | 7.789 | 8.006 | 1.03× |
| `bm_template` | 31.656 | 51.562 | 1.63× |
| `bm_template_render` | 113.185 | 161.694 | 1.43× |
| `bm_throw` | 1.610 | 1.350 | 0.84× |
| `bm_wordfreq` | 1.692 | 1.647 | 0.97× |

Next: profile nullable receiver checks (`nil_recv_loop`), per-byte output (`so_mandelbrot`) and line allocation (`io_wordcount`). For compatibility, extend guard-based narrowing to unions of user classes and class-pattern `case` before targeting the tree walkers.

## Historical native compatibility at `afbb6fcfb4`

**61 of 75 (81.3%)** unmodified `benchmark/bm_*.rb` programs from Spinel 2026.12.22.1 (`955e161b4b`) compiled to native executables and matched CRuby 4.0.10 on exit success, stdout and stderr. No previous matches were lost. The remaining 14 were rejected before code generation. The `--coverage` minimum is 80% (60 programs). This is coverage of a specific benchmark release, not a percentage of the Ruby specification.

| New matches | Compiler changes |
|---|---|
| `bm_template`, `bm_json_parse`, `bm_huffman` | UTF-8 indexing and slicing, byte arrays, ordered string maps and string-array writes |
| `bm_fasta` | Integer globals and string constants |
| `bm_life`, `bm_throw` | Nested value blocks, `sum`, `count`, `_1` and statically resolved tail `yield` |
| `bm_so_lists` | Integer ranges, deque operations, array equality and loop-local visibility |
| `bm_io_wordcount` | Native file blocks, line iteration, `strip`, output and deletion |

### Optimization decisions

- `recursion` tabulates up to 256 **non-base** inputs of a proven closed, nonnegative additive recurrence. The base interval is computed directly; negative and unproven inputs keep the general method. This avoids exponential recomputation without caching arbitrary calls.
- `reduction` can reuse the result of an invariant scalar kernel across a loop when its only writes are to local, non-escaping scratch. The first call stays behind the entry test. Per-iteration arithmetic remains checked; argument changes, output, calls from the kernel and writes through aliases veto reuse.
- Integer arrays drain by moving a head index and offsetting sparse keys. Repeated `shift` no longer requires moving the remaining dense entries. Reversal of a sparse array does not materialize missing elements.
- `reduction` can transfer a whole backing store to an empty destination for a complete `shift` or `pop` drain. Array identities stay in place. Nonempty destinations retain ordered element transfers.
- `local` can append to a text accumulator after evaluating the right-hand side. Indexing and slicing borrow text when the subscript cannot change the receiver. Single-character ASCII comparisons test the leading byte at a checked character position, not a byte offset.

The five new programs that require neither `ARGV` nor filesystem access (`life`, `json_parse`, `throw`, `so_lists`, `template`) also matched CRuby stdout on Node WASI. The native file subset reads UTF-8 snapshots and does not provide a general `IO` implementation. The Rails tests use embedded Ruby hosts, not standalone Rails AOT.

### Native measurements

Apple M5 Pro, Blood 0.0.25, Spinel 2026.12.22.1, CRuby 4.0.10, Hyperfine 2.0.0. All 61 pairs passed preflight against the original source before timing. No shell, three warmups, 15 timed runs per executable; startup included, compilation excluded. Speedup is Spinel median divided by hgb median. Counts use unrounded times.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| Previous 53, remeasured | 37/53 | 1.77× | 1.08× | 650.541 | 1707.768 |
| Newly supported | 6/8 | 1.19× | 1.06× | 92.815 | 125.039 |
| All matches | 43/61 | 1.68× | 1.08× | 743.355 | 1832.807 |
| Without `range_each` and `histogram` | 41/59 | 1.46× | 1.07× | 739.969 | 1480.426 |
| Both medians above 5 ms | 20/26 | 1.33× | 1.08× | 664.975 | 1286.022 |

With a 1.05× threshold in either direction, 34 favored hgb, 14 favored Spinel and 13 were close. In particular `life` was within 0.2%. The geometric mean is sensitive to large loop reductions; absolute times also varied across runs on this shared machine. Use the paired results, not changes in historical absolute times, to compare compilers. These results do not measure Rails throughput.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 29.308 | 29.708 | 1.01× |
| `bm_attr_accessor` | 1.198 | 23.854 | 19.91× |
| `bm_bigint_fib` | 1.450 | 1.305 | 0.90× |
| `bm_binary_trees` | 1.795 | 2.657 | 1.48× |
| `bm_csv_process` | 75.320 | 265.515 | 3.53× |
| `bm_fannkuch` | 4.017 | 4.285 | 1.07× |
| `bm_fasta` | 4.295 | 4.384 | 1.02× |
| `bm_fib` | 1.192 | 20.177 | 16.93× |
| `bm_gcbench` | 87.453 | 392.448 | 4.49× |
| `bm_getivar` | 1.264 | 1.428 | 1.13× |
| `bm_getivar_module` | 1.251 | 1.416 | 1.13× |
| `bm_handle_read_loop` | 43.688 | 127.461 | 2.92× |
| `bm_handle_readonly_param` | 8.944 | 28.347 | 3.17× |
| `bm_histogram` | 2.257 | 131.436 | 58.23× |
| `bm_huffman` | 5.682 | 4.443 | 0.78× |
| `bm_inline` | 3.721 | 29.037 | 7.80× |
| `bm_io_wordcount` | 17.747 | 17.522 | 0.99× |
| `bm_json_lib_parse` | 16.414 | 18.660 | 1.14× |
| `bm_json_parse` | 13.215 | 20.431 | 1.55× |
| `bm_keyword_args` | 1.453 | 1.432 | 0.99× |
| `bm_life` | 12.445 | 12.466 | 1.00× |
| `bm_linked_list` | 3.350 | 16.836 | 5.03× |
| `bm_loops_times` | 6.600 | 18.126 | 2.75× |
| `bm_mandel_term` | 3.708 | 1.740 | 0.47× |
| `bm_matmul` | 3.257 | 3.524 | 1.08× |
| `bm_nbody` | 1.495 | 1.375 | 0.92× |
| `bm_nested_loop` | 1.465 | 1.368 | 0.93× |
| `bm_nil_recv_loop` | 56.210 | 30.677 | 0.55× |
| `bm_nqueens` | 2.274 | 5.053 | 2.22× |
| `bm_object_new` | 1.952 | 1.834 | 0.94× |
| `bm_object_new_init` | 1.536 | 1.812 | 1.18× |
| `bm_object_new_no_escape` | 1.638 | 1.681 | 1.03× |
| `bm_partial_sums` | 3.090 | 9.915 | 3.21× |
| `bm_pidigits` | 1.370 | 1.513 | 1.10× |
| `bm_range_each` | 1.129 | 220.946 | 195.68× |
| `bm_rbs_items` | 3.186 | 6.503 | 2.04× |
| `bm_rbs_items_control` | 2.871 | 2.669 | 0.93× |
| `bm_rbtree` | 7.902 | 12.633 | 1.60× |
| `bm_reader_index` | 102.518 | 97.785 | 0.95× |
| `bm_ruby_xor` | 19.407 | 37.917 | 1.95× |
| `bm_send_bmethod` | 1.439 | 1.274 | 0.89× |
| `bm_send_cfunc_block` | 1.196 | 30.243 | 25.29× |
| `bm_send_rubyfunc_block` | 31.090 | 33.072 | 1.06× |
| `bm_setivar` | 7.740 | 7.973 | 1.03× |
| `bm_setivar_object` | 8.820 | 8.594 | 0.97× |
| `bm_setivar_young` | 6.878 | 7.003 | 1.02× |
| `bm_sieve` | 10.686 | 9.417 | 0.88× |
| `bm_so_lists` | 6.552 | 11.858 | 1.81× |
| `bm_so_mandelbrot` | 34.721 | 14.107 | 0.41× |
| `bm_spectral_norm` | 1.841 | 1.695 | 0.92× |
| `bm_splay` | 6.894 | 7.615 | 1.10× |
| `bm_str_concat` | 1.231 | 1.268 | 1.03× |
| `bm_str_readonly_param` | 2.327 | 2.059 | 0.88× |
| `bm_structaref` | 1.461 | 2.401 | 1.64× |
| `bm_structaset` | 5.672 | 5.673 | 1.00× |
| `bm_sudoku` | 4.318 | 2.379 | 0.55× |
| `bm_tak` | 9.429 | 10.271 | 1.09× |
| `bm_tarai` | 7.618 | 8.112 | 1.06× |
| `bm_template` | 31.702 | 52.634 | 1.66× |
| `bm_throw` | 1.177 | 1.301 | 1.11× |
| `bm_wordfreq` | 1.491 | 1.542 | 1.03× |

Next priorities: reduce per-byte output costs while preserving writes before traps, track read-only array arguments across calls, and extend typed hashes to deletion and heterogeneous values. Keep both raw output streams in the gate, including for workloads that print timing information.

## Historical native compatibility at `57d386f249`

**53 of 75 (70.7%)** unmodified Spinel 2026.12.22.1 programs matched CRuby 4.0.10, including every previous match. All 53 accepted files ran successfully with byte-identical stdout and stderr. The other 22 failed the front end. The `--coverage` threshold is now 65% (49 files). This is benchmark coverage, not a Ruby conformance percentage.

| Newly matched programs (omit `bm_`) | Relevant compiler support |
|---|---|
| `linked_list`, `binary_trees`, `gcbench`, `nil_recv_loop`, `rbtree`, `splay` | Recursive nullable class fields, checked receivers, integer powers and branch results |
| `rbs_items`, `rbs_items_control`, `nbody` | Object arrays, instance method signatures, shared fallback arrays and floating-point constants |
| `csv_process`, `wordfreq` | Ordered String-to-Integer hashes, string arrays, splitting and conversion |
| `bigint_fib`, `pidigits` | Growing integer recurrences and Blood big integers |

### What the compiler can skip

- `reduction` replaces literal-range sums of nonnegative terms, including periodic floor remainders, with a checked addition. The compiler sums complete cycles and at most two partial cycles. If the proof overflows or the body can exit early, it keeps the loop.
- `local` and `reduction` together run an invariant scan into private scratch once, **only after the outer loop's entry test succeeds**. The consuming loop can read the results but cannot change the scan's inputs. Calls and possible mutation through aliases prevent the transformation.
- `arena` rewinds isolated object pools only on successful loop re-entry. Objects created before the loop and results from the last iteration remain live. Incoming handles, possible cross-pool capture and paths bypassing a required reset block reuse. This is not a general garbage collector.

WASI on Node matched CRuby output for `bigint_fib`, `histogram`, `range_each` and `gcbench`. The Chatwoot and Fizzy helper comparisons and the separate Rails host tests passed; this does not imply that hgb can AOT-compile a complete Rails application.

### Native measurements

Apple M5 Pro, Blood 0.0.25, Spinel 2026.12.22.1 (`955e161b4b`), Hyperfine 2.0.0. All 53 pairs passed the CRuby output gate before timing. Three warmups and 15 runs per executable, no shell or compilation, process startup included. Speedup = Spinel median / hgb median; higher favors hgb. Aggregates use unrounded medians.

| Paired set | hgb wins | Geometric mean | Median speedup | Sum of hgb medians (ms) | Sum of Spinel medians (ms) |
|---|---:|---:|---:|---:|---:|
| Previous 40, remeasured | 21/40 | 1.63× | 1.01× | 395.965 | 908.005 |
| Newly supported | 7/13 | 1.45× | 1.29× | 147.259 | 304.487 |
| All matches | 28/53 | 1.58× | 1.01× | 543.224 | 1212.492 |
| Without `range_each` and `histogram` | 26/51 | 1.34× | 1.01× | 539.910 | 861.921 |
| Both medians above 5 ms | 17/22 | 1.31× | 1.09× | 472.195 | 704.088 |

Large wins skew the mean. With a 1.05× threshold in either direction, 22 favored hgb, 22 favored Spinel and 9 were close. Short runs include startup noise. The historical 40-case comparison below had more individual wins but less aggregate speedup. Treat these as results on this machine, not estimates of Rails throughput.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 31.035 | 31.451 | 1.01× |
| `bm_attr_accessor` | 1.241 | 23.752 | 19.14× |
| `bm_bigint_fib` | 1.521 | 1.368 | 0.90× |
| `bm_binary_trees` | 1.830 | 2.687 | 1.47× |
| `bm_csv_process` | 47.783 | 90.424 | 1.89× |
| `bm_fannkuch` | 1.773 | 1.502 | 0.85× |
| `bm_fib` | 9.169 | 13.669 | 1.49× |
| `bm_gcbench` | 33.598 | 129.853 | 3.86× |
| `bm_getivar` | 1.450 | 1.295 | 0.89× |
| `bm_getivar_module` | 1.498 | 1.284 | 0.86× |
| `bm_handle_read_loop` | 31.796 | 92.874 | 2.92× |
| `bm_handle_readonly_param` | 8.202 | 27.941 | 3.41× |
| `bm_histogram` | 2.211 | 131.168 | 59.33× |
| `bm_inline` | 3.457 | 26.779 | 7.75× |
| `bm_json_lib_parse` | 17.418 | 18.879 | 1.08× |
| `bm_keyword_args` | 1.608 | 1.418 | 0.88× |
| `bm_linked_list` | 3.154 | 16.573 | 5.25× |
| `bm_loops_times` | 6.637 | 17.973 | 2.71× |
| `bm_mandel_term` | 3.845 | 1.759 | 0.46× |
| `bm_matmul` | 3.295 | 3.449 | 1.05× |
| `bm_nbody` | 1.521 | 1.434 | 0.94× |
| `bm_nested_loop` | 1.525 | 1.306 | 0.86× |
| `bm_nil_recv_loop` | 35.381 | 30.476 | 0.86× |
| `bm_nqueens` | 7.848 | 4.956 | 0.63× |
| `bm_object_new` | 1.925 | 1.804 | 0.94× |
| `bm_object_new_init` | 1.972 | 1.826 | 0.93× |
| `bm_object_new_no_escape` | 1.770 | 1.657 | 0.94× |
| `bm_partial_sums` | 3.046 | 9.848 | 3.23× |
| `bm_pidigits` | 1.447 | 1.407 | 0.97× |
| `bm_range_each` | 1.103 | 219.403 | 198.85× |
| `bm_rbs_items` | 3.051 | 6.448 | 2.11× |
| `bm_rbs_items_control` | 3.155 | 2.543 | 0.81× |
| `bm_rbtree` | 7.413 | 12.519 | 1.69× |
| `bm_reader_index` | 100.142 | 98.051 | 0.98× |
| `bm_ruby_xor` | 19.036 | 37.424 | 1.97× |
| `bm_send_bmethod` | 1.466 | 1.389 | 0.95× |
| `bm_send_cfunc_block` | 1.223 | 29.999 | 24.54× |
| `bm_send_rubyfunc_block` | 30.901 | 31.058 | 1.01× |
| `bm_setivar` | 5.646 | 5.695 | 1.01× |
| `bm_setivar_object` | 5.651 | 5.719 | 1.01× |
| `bm_setivar_young` | 5.704 | 5.685 | 1.00× |
| `bm_sieve` | 13.158 | 8.416 | 0.64× |
| `bm_so_mandelbrot` | 35.004 | 13.973 | 0.40× |
| `bm_spectral_norm` | 1.862 | 1.685 | 0.90× |
| `bm_splay` | 5.615 | 7.249 | 1.29× |
| `bm_str_concat` | 1.527 | 1.320 | 0.86× |
| `bm_str_readonly_param` | 2.230 | 1.969 | 0.88× |
| `bm_structaref` | 1.562 | 2.476 | 1.59× |
| `bm_structaset` | 5.906 | 6.527 | 1.11× |
| `bm_sudoku` | 4.121 | 2.394 | 0.58× |
| `bm_tak` | 9.332 | 10.223 | 1.10× |
| `bm_tarai` | 7.671 | 8.010 | 1.04× |
| `bm_wordfreq` | 1.792 | 1.505 | 0.84× |

Next: narrow checks on nullable receivers after a dominating guard, measure output buffering that preserves pre-trap bytes, and extend key/value handling to hash literals and deletion. Keep the full corpus and previous matches in scope when comparing revisions.

## Historical native compatibility and speed at `9d30340783`

`bench/spinel.rb ./hgb /path/to/spinel build/coverage --coverage` (run with CRuby 4.0.10) checked all 75 unmodified `benchmark/bm_*.rb` files in Spinel 2026.12.22.1 (`955e161b4b`). **40 of 75 (53.3%)** ran natively with successful exit and byte-identical stdout and stderr, up from 25. All previous matches remain. Another 34 failed the front end; `bm_bigint_fib` passed `--check` but overflowed signed 64-bit arithmetic. This is not Ruby specification or Rails compatibility coverage.

The 15 additions exercise byte strings, floating-point math and arrays, numeric pair results, byte output, parallel assignment, method control flow and JSON size queries. The `values` pass avoids the object pool when mutation and object identity are unobservable. `local` reclaims non-escaping arrays and specializes dense updates. `reduction` handles invariant indexed updates, monotone sums and dead Float accumulators. It preserves potentially trapping calculations and calls with effects. The partial sums benchmark only prints two sums, so the optimized executable need not compute every unobserved intermediate. Small positive powers of fractions can also round to zero; the fast path requires a proven underflow bound.

### Paired native wall times

Apple M5 Pro, Blood 0.0.25, Spinel 2026.12.22.1, Hyperfine 2.0.0. Each pair passed the CRuby 4.0.10 output gate before timing. Medians in milliseconds, three warmups then 15 runs, no shell or compilation, startup included. Speedup is Spinel time divided by hgb time; above 1 favors hgb. Counts use unrounded values. The last three local workloads are **excluded** from the 40-file corpus comparison.

- All 40 compatible Spinel programs: **27 wins, 1.36× geometric mean**, 1.07× median speedup. Summing one median per program gives 889.585 ms vs 979.255 ms. With a 5% speedup threshold in either direction, 21 favored hgb, 9 favored Spinel, and 10 were close.
- `bm_send_cfunc_block` iterates an empty array and `bm_attr_accessor` repeatedly reads a constant field. Excluding these two outsized wins leaves 1.17× geometric mean. For the 20 cases where both medians exceeded 5 ms the summed times were within 1%.
- The previous 13-case selection (including the three local inputs) went from 6 wins and 0.90× to 10 wins and 1.37×. The 15 newly compatible files alone had 8 wins and 1.11×. Short timings are sensitive to process startup. These results do not measure Rails throughput.

| Input | hgb (ms) | Spinel (ms) | Speedup |
|---|---:|---:|---:|
| `bm_ackermann` | 32.759 | 35.944 | 1.10× |
| `bm_attr_accessor` | 1.184 | 25.446 | 21.48× |
| `bm_fannkuch` | 1.719 | 1.458 | 0.85× |
| `bm_fib` | 9.815 | 15.364 | 1.57× |
| `bm_getivar` | 1.301 | 1.277 | 0.98× |
| `bm_getivar_module` | 1.219 | 1.224 | 1.00× |
| `bm_handle_read_loop` | 36.957 | 105.568 | 2.86× |
| `bm_handle_readonly_param` | 9.960 | 32.760 | 3.29× |
| `bm_histogram` | 204.480 | 130.873 | 0.64× |
| `bm_inline` | 4.243 | 30.224 | 7.12× |
| `bm_json_lib_parse` | 16.207 | 18.428 | 1.14× |
| `bm_keyword_args` | 1.246 | 1.478 | 1.19× |
| `bm_loops_times` | 7.761 | 21.869 | 2.82× |
| `bm_mandel_term` | 3.779 | 1.778 | 0.47× |
| `bm_matmul` | 3.280 | 3.648 | 1.11× |
| `bm_nested_loop` | 1.236 | 1.235 | 1.00× |
| `bm_nqueens` | 8.844 | 5.608 | 0.63× |
| `bm_object_new` | 1.667 | 1.812 | 1.09× |
| `bm_object_new_init` | 1.761 | 1.857 | 1.05× |
| `bm_object_new_no_escape` | 1.457 | 1.747 | 1.20× |
| `bm_partial_sums` | 3.095 | 9.968 | 3.22× |
| `bm_range_each` | 263.117 | 233.457 | 0.89× |
| `bm_reader_index` | 104.048 | 98.484 | 0.95× |
| `bm_ruby_xor` | 22.789 | 43.515 | 1.91× |
| `bm_send_bmethod` | 1.158 | 1.200 | 1.04× |
| `bm_send_cfunc_block` | 1.168 | 33.243 | 28.47× |
| `bm_send_rubyfunc_block` | 33.467 | 33.370 | 1.00× |
| `bm_setivar` | 5.861 | 6.059 | 1.03× |
| `bm_setivar_object` | 5.872 | 6.020 | 1.03× |
| `bm_setivar_young` | 6.577 | 7.314 | 1.11× |
| `bm_sieve` | 15.899 | 10.514 | 0.66× |
| `bm_so_mandelbrot` | 35.889 | 14.094 | 0.39× |
| `bm_spectral_norm` | 1.750 | 1.668 | 0.95× |
| `bm_str_concat` | 1.361 | 1.403 | 1.03× |
| `bm_str_readonly_param` | 2.147 | 2.443 | 1.14× |
| `bm_structaref` | 1.202 | 2.732 | 2.27× |
| `bm_structaset` | 7.590 | 7.778 | 1.02× |
| `bm_sudoku` | 4.089 | 2.453 | 0.60× |
| `bm_tak` | 11.356 | 12.771 | 1.12× |
| `bm_tarai` | 10.274 | 11.168 | 1.09× |
| `arrays` | 4.931 | 4.342 | 0.88× |
| `loop` | 14.347 | 15.511 | 1.08× |
| `puts` | 1.293 | 3.558 | 2.75× |

Next priorities: reduce repeated index normalization in histograms, batch byte output without losing data on traps, and tighten shift and array bounds proofs in search loops. Keep the negative-index, sparse aliasing, overflow and observable-output tests as gates.

## Historical compatibility follow-up after `c28ada4378`

Use `bench/spinel.rb` as described in the [README](../guides/benchmarks.md#loop-array-and-output-benchmarks) with Spinel 2026.12.22.1. CRuby 4.0.10 is the oracle. This is coverage of that release's 75 `benchmark/bm_*.rb` files, **not** overall Ruby compatibility. `--check` accepted 26, up from 18. Native execution matched 25, up from 17; `bm_bigint_fib` still overflowed. The new matches were `getivar_module`, `keyword_args`, `nqueens`, `object_new_no_escape`, `range_each`, `send_bmethod`, `send_cfunc_block` and `setivar_young`. The 500-million-element range used direct execution and stdout comparison rather than `--diff`'s ten-second deadline.

Native process wall time in milliseconds on the M5 Pro, median of 15 runs after three warmups, no shell or compilation. Both native executables had to produce the same output and exit successfully before timing. The last three inputs are local hgb benchmarks. Do not extrapolate short, startup-dominated timings to Rails throughput.

| Input | hgb | Spinel |
|---|---:|---:|
| `bm_fib` | 8.976 | 13.708 |
| `bm_ackermann` | 29.093 | 29.683 |
| `bm_loops_times` | 27.342 | 17.921 |
| `bm_nqueens` | 8.565 | 4.934 |
| `bm_keyword_args` | 1.648 | 1.472 |
| `bm_send_bmethod` | 1.463 | 1.298 |
| `bm_inline` | 9.965 | 26.742 |
| `bm_setivar_young` | 5.623 | 5.737 |
| `bm_object_new_no_escape` | 5.232 | 1.551 |
| `bm_sieve` | 20.439 | 8.367 |
| `arrays` | 4.455 | 3.665 |
| `loop` | 12.498 | 12.598 |
| `puts` | 1.680 | 3.523 |

The old dense-array numbers below no longer represent the default compiler. A separate side-by-side check of `bm_loops_times` was 27.141 ms at `c28ada4378` versus 27.001 ms now. The slowdown predates these iterator changes. Next experiments: preserve a dense representation where no alias can create a hole, and avoid pooled allocation of non-escaping instances. Keep sparse reads and writes, alias mutation and constructor effects in the differential tests.

## Historical post-optimization comparison

Same machine, pinned sources and timing protocols as below. `none` disables optional passes on the **current** compiler, not the frontend changes. Native and WASI columns are separate comparisons; numbers are medians in milliseconds. `overflow` is an execution failure, not a timing. `ARGV` is rejected by hgb's WASI frontend, so the corresponding Spinel-only module isn't timed.

| Workload | Native none | Native hgb | Native Spinel | WASI hgb | WASI Spinel |
|---|---:|---:|---:|---:|---:|
| Integer recurrence | 14.182 | 13.611 | 13.554 | 12.374 | overflow |
| Array updates | 4.492 | 3.534 | 3.931 | 3.298 | overflow |
| Repeated integer output | 1.119 | 1.104 | 3.116 | 0.088 | 2.957 |
| Spinel nested loops | 1.077 | 1.088 | 1.203 | 0.051 | 0.351 |
| Spinel Tak | 9.867 | 9.918 | 10.798 | 11.017 | 16.006 |
| Spinel Tarai | 8.140 | 8.067 | 8.651 | 7.432 | 11.596 |
| CRuby Fibonacci, result printed | 12.393 | 6.218 | 9.861 | 3.407 | 11.431 |
| RubyBench dispatch, extracted | 3.391 | 3.349 | 3.480 | 3.360 | overflow |
| RubyBench indexed arithmetic, adapted | 8.970 | 8.982 | 16.891 | 12.025 | 22.939 |
| Spinel Ackermann | 31.081 | 31.138 | 31.586 | 7.735 | 30.087 |
| Spinel `bm_loops_times` | 9.266 | 9.151 | 19.382 | 12.024 | 19.471 |
| Spinel `bm_fib` | 14.656 | 9.423 | 14.542 | ARGV | — |

All 12 native pairs and both hgb configurations on the 11 WASI-compatible inputs matched CRuby stdout and exited successfully. The large repeated-output win predates these passes. Treat small timing differences as noise. This is not a random sample of Ruby applications.

- The array gate passed: 500k RSS 8.75 → 5.55 MiB, 250k time 2.630 → 2.226 ms and 32 elements 1.122 → 1.082 ms. Separate 500k ablation: 4.191 ms baseline, 3.855 reserve only, 3.701 bounds only, 3.736 forwarding only, 3.369 combined. The emitter keeps a single dominating store and invalidates conservatively for unknown aliases. It does not hoist arbitrary lengths.
- The bounded model matched 2,824 states and 10,328 transitions. The mutant produced a three-action stale-read witness. This checks a model, not all generated code.
- Recursive lowering retains checked calls outside the certified region. The two recursive calls in the original Fibonacci IR remain; only the sum inside the worker can omit the overflow check. The proof uses the maximum nonnegative base result and minimum positive decrease to bound the entire binary call tree. Tak and Tarai do not qualify.
- `HGB_HARNESS=once` now passes original `fib`, `loops-times` and `send_rubyfunc_inline` files, including their assertions. This runs one yield and does not measure the full upstream harness. CRuby `app_tarai`, `loop_whileloop2`, `so_ackermann` and `so_nested_loop` also matched. Spinel `bm_sieve` and CRuby `app_factorial` parse but trap on a sparse write and i64 overflow respectively. `bm_inline`, `so_sieve`, N-body and Optcarrot remain unsupported.
- Ledger batch measurements used 5 measured rounds after 2 warmups with 2,048 rows per dispatch sample. For 1,024-row batches CRuby dispatch took 70.5 µs Ruby, 58 µs scalar native, 7 µs batch; corresponding SQLite-backed requests took 1.116, 1.079 and 1.004 ms. JRuby dispatch took 59.5, 129.5 and 25.5 µs respectively. Do not project kernel ratios onto request throughput.
- A 5,000-step integer accumulation in the Blood interpreter took 3.704 ms versus 1.317 ms in a profile-built executable (process startup included). One observed receiver and method; not a Rails speedup.
- `bench/targets.mjs` on the recurrence produced a 2,565-byte freestanding module and a 15,697-byte WASI command, unchanged by `llvm-strip`. The native library was 118,327 bytes (118,368 after `strip -x`). Use the benchmark to separate host launch, module compilation, instance construction and bound-call costs.

## Historical baseline and scope

hgb `2d26e747bf`, Blood 0.0.25, [Spinel 2026.12.22.1](https://github.com/matz/spinel/releases/tag/2026.12.22.1) (`955e161b4b`, Apple Clang 21), CRuby 4.0.10 as output oracle, Apple M5 Pro, arm64 macOS. Default compiler settings. These are selected integer kernels, not a Ruby compatibility score, Rails throughput or a comparison of interpreter speeds.

Median milliseconds; lower is better. Native: Hyperfine 2, fresh process, three warmups and 15 measured runs, no shell, output discarded. WASI: Node 24.22.3, module compiled once, five warmups and 15 measured runs, alternating order, new WASI context and instance each time, stdout to `/dev/null`. The WASI numbers exclude Node startup and module compilation. Compare **within** a target, not across the two timing methods. Every timed binary first exited successfully and matched CRuby stdout byte for byte.

| Workload | hgb native | Spinel native | hgb WASI | Spinel WASI |
|---|---:|---:|---:|---:|
| hgb `loop`, 4M dependent updates | 13.326 | 12.614 | 14.948 | overflow |
| hgb `arrays`, 500k items × 6 passes | 4.065 | 3.617 | 4.422 | overflow |
| hgb `puts`, 50k identical integers | 1.069 | 3.268 | 0.130 | 3.642 |
| Spinel `bm_nested_loop` | 1.116 | 1.196 | 0.063 | 0.430 |
| Spinel `bm_tak` | 9.381 | 10.220 | 13.105 | 19.142 |
| Spinel `bm_tarai` | 7.583 | 8.103 | 8.775 | 13.787 |
| CRuby `app_fib`, result printed | 11.632 | 9.243 | 9.789 | 13.655 |
| RubyBench `send_rubyfunc_inline`, extracted | 3.298 | 3.697 | 3.997 | overflow |
| RubyBench `loops-times`, adapted | 9.438 | 18.026 | 17.528 | 28.561 |

A second native measurement alternated launch order across 21 pairs after four warmups, using Ruby `system` and a monotonic clock. It retained the large output and indexed-loop wins (2.07× and 1.78× respectively), and the array and Fibonacci losses. The dependent loop changed leader, and the dispatch and nested-loop leads shrank to ~2%. Treat those three as inconclusive. Constant-trip loops may be simplified by the backend. Repeated `puts` exercises formatting and buffering, not terminal throughput.

The nine uncompressed WASI modules were 15,742–23,412 bytes for hgb and 710,539–947,526 bytes for Spinel. The latter supports a broader runtime; do not extrapolate this size difference to arbitrary applications. Spinel's `wasm32-wasi` uses 32-bit integers here: the recurrence raised on multiplication; the array and dispatch reductions raised on addition. No overflow run was timed. hgb kept checked signed 64-bit integers, not Ruby bignums.

## Passes, in order

### 1. Capacity inference and versioned array facts

A disposable experiment on `bench/arrays.rb` changed only the emitted Blood. Each variant matched the three CRuby output lines on native and WASI. These are **not implemented compiler passes**. The control was timed again in the same series.

| Cumulative variant | Native median (ms) | Peak RSS (MiB) |
|---|---:|---:|
| Existing emitter | 4.194 | 8.75 |
| Reserve 500,000 before the first push | 3.755 | 5.55 |
| Direct indexed store and forward stored value to sum | 3.425 | 5.56 |
| Also cache length outside inner loop | 3.387 | 5.55 |
| Spinel, original Ruby | 3.667 | 6.97 |

- [x] In `src/compiler.blood`, recognize `a = []; i = 0; while i < N; a << expr; i += 1; end` structurally. Require a stable nonnegative bound, one unconditional append per iteration, no escape or effectful calls, and checked count-to-byte arithmetic. Start with small literal bounds under a memory cap. Emit `reserve(N)` on the new vector, not `Array.new(N, value)`. Do not evaluate the bound early or twice. Never recognize a benchmark by name or literal value.
- [x] Track array **identity**, a length version and a content version rather than invalidating everything after each store. Assignment aliases the identity; append or an unresolved call kills both facts. Proven in-bounds element stores kill content facts but preserve length. A read may reuse the stored value only for the same identity and index with no intervening observable effect. Keep checked Blood indexing; first eliminate Ruby negative-index conversion and append dispatch, not the final memory safety check.
- [x] Compare generated binaries with optimizations on/off and CRuby on 0, 1, 31, 32, 33 and 500,000 elements. Include aliases passed twice, a callee that pushes, negative indices, a write at length, repeated writes and mutations inside the index or value expression. For sparse reads/writes, overflow and unsupported Ruby behavior compare **trap class and prior output** with unoptimized hgb, not CRuby's `nil` semantics.
- [x] Ship gate: median RSS below 6 MiB on this fixture and machine, ≥10% native speedup on two sizes, no output differences on either target and no >5% stable regression on `times` or small arrays. Test each subpass separately. Length hoisting alone is a low priority given the small measured delta.

### 2. Make fast paths explainable and independently checkable

- [x] Add an opt-in optimization report to `--inspect` in `src/inspect.blood`. For each candidate record the source span, alias identities, induction interval, side-effect assumptions, chosen rewrite or rejection reason. Bind facts to the typed program, not just source text. Recheck them locally before emitting a fast path; unknown means use the existing lowering.
- [x] Extend `src/model.blood` with two independent transition functions: ordinary dense-array execution and the candidate pass. Use Blood `verify` to enumerate short traces with two aliases, lengths 0–3 and indices around both ends. Compare results, mutations, output order and traps. Deliberately remove one invalidation and require a witness. Turn minimal witnesses into CRuby or hgb regression cases as appropriate. A finite model catches mistakes; it does not prove the rewrite for all inputs.
- [x] Add pass-level bisection using stable decision IDs so a failing `--diff` can isolate the first unsafe rewrite. Preserve source and inputs in the reproducer, never silently run a Ruby fallback in production.

### 3. Specialize arithmetic by proven range, not method name

- [x] Propagate integer intervals and signs through `src/infer.blood` into code generation, with widening at loop back-edges. For `%` with proven positive divisor and nonnegative dividend, try unsigned remainder; otherwise retain floor remainder, including zero and `INT64_MIN % -1` handling. Keep intermediate multiplication checked even if the final remainder fits.
- [x] Study the native Fibonacci loss using emitted IR and call counts. Compare checked recursive lowering with a worker specialized to a proven argument range. Only split out a worker when it reduces checks or spills; do not replace recursion with memoization, precompute a constant benchmark answer, or change stack/error behavior. Include Tak and Tarai as negative controls.
- [x] Gate on checked outputs for negative operands, both integer limits, zero divisors and dynamic seeds. Measure native and WASI independently. Keep i64 on WASI unless **all intermediates** fit a narrower type; benchmark overflow cases are mandatory negative tests.

### 4. Compile whole Ruby regions instead of crossing a bridge per scalar

- [x] Use typed call-graph summaries to find pure regions between I/O or Active Record calls. Compare scalar versus batched Rails service entry points at 1, 8, 64 and 1,024 rows. A prior 200k-call Ledger pricing probe was slower through the native bridge (12.48 vs 11.52 ms); measure conversion costs, database-backed request latency and native time separately.
- [x] For the experimental Blood interpreter, count back-edges and observe argument types **offline**. Feed a profile into the next AOT build, not into a runtime code generator. Enter compiled regions only after checking receiver identity, method version and shape. If a guard fails, stay in the interpreter before any effects. Never replay a write, callback or external call. Validate method redefinition and alias changes with differential traces.
- [x] Prioritize `Integer#times`, `elsif`, explicit returns, numeric separators and harness load-time branches. Lower a `times` block only when capture, control flow and receiver semantics are supported. Replace the adapted RubyBench `loops-times` with the original body and require its own result assertion. Track original-file coverage separately from kernel speed.

### 5. Make small deployment targets a supported interface

- [x] Expose the existing emit-to-Blood route as explicit WASI and library targets. Reject unsupported host dependencies before linking. Define a typed export manifest with argument widths, trap protocol and required imports; generate C and JavaScript bindings from that single manifest.
- [x] Keep separate baselines for cold compilation, host startup, fresh instantiation and repeated calls to one instance. Test no-import modules, i64 BigInt arguments and results, signed boundaries, a deliberate trap, reset after failure and large stdout. Report artifact bytes before and after optional stripping.
- [x] Feasibility check already run: remove the generated CLI `main` from `bench/loop.rb`'s Blood output, retain `rb_advance` unchanged and add `@export("advance") pub fn advance(n: i64) -> i64 { rb_advance(n) }` with a matching FFI grant. A C caller linked to a 118,333-byte dylib and Node loaded a 2,561-byte import-free `wasm32-unknown-unknown` module. Both returned `111912599` for 4,000,000; the C caller also checked `blood_last_trap_code()`. This used a manual wrapper, not an hgb CLI flag.

## Reproducing the comparison

The instructions below reproduce the historical baseline. For the new comparison use `./hgb "$file" --passes none -o "$out/base"` alongside the default build, and `./hgb "$file" --target wasi -o "$out/hgb.wasm"` instead of creating a manual Blood package. Run `bash test/optimizations.sh ./hgb`, `bash test/targets.sh ./hgb`, `bash test/profile.sh ./hgb`, `ruby --disable-gems test/syntax.rb ./hgb` and `ruby --disable-gems test/project.rb ./hgb /path/to/ruby-bench` for correctness. The original Spinel files now also include `bm_fib`, `bm_ackermann` and `bm_loops_times`. Use `bench/rails_batch.rb` inside the generated native host for per-batch and request measurements.

Use [CRuby `benchmark/`](https://github.com/ruby/ruby/tree/9a767755cb013123d0b52d530299a767bc17e5a4/benchmark), [RubyBench](https://github.com/ruby/ruby-bench/tree/ad736c2140ac3baa10b7fab4ed18f760f27a47d9/benchmarks) and [Spinel's benchmark directory](https://github.com/matz/spinel/tree/955e161b4b/benchmark). Keep the exact same input for both compilers.

- Run `./hgb run FILE --diff` on untouched CRuby `app_fib.rb` and `app_tak.rb`. They normally print nothing. For timing `app_fib.rb`, change only the last call to `puts fib(34)` so the result is observable. The three Spinel workloads in the table are unmodified. Spinel also ran `bm_ackermann`, `bm_fib`, `bm_inline`, `bm_loops_times` and `bm_sieve` against CRuby; hgb rejected those five. CRuby `app_factorial`, `app_tarai`, `loop_whileloop2`, `so_ackermann`, `so_nested_loop` and `so_sieve` also failed hgb's frontend.
- The complete RubyBench loader uses top-level conditional loading that `hgb run --check` rejects at `lib/harness/loader.rb:10` for `fib`, `send_rubyfunc_inline`, `loops-times`, `nbody` and `optcarrot`. CRuby ran the first four with `HARNESS=once`. The dispatch kernel keeps lines 6–20 of `send_rubyfunc_inline.rb`, followed by `puts send_rubyfunc_inline_driver(10000000)`. For `loops-times`, use locals `u = 5`, `r = 7`, `a = Array.new(10000, 0)`, replace both `4000.times` loops with `while` loops from 0 to 3999, preserve the two additions and print `a[r]`. Expected outputs: `200000040000000` and `8007`. These are **not** passes of the RubyBench harness.
- Use `nix develop`, the release Spinel compiler and its WASI runtime (`make wasm-rt` with WASI SDK 35). For Blood set `BLOOD_CC` and `BLOOD_WASM_LD` to unwrapped Clang and wasm-ld 21.1.8 with wasm32 support. From the hgb root, for each trusted input:

```sh
set -eu
file=bench/puts.rb
out=$(mktemp -d)
ruby --disable-gems "$file" > "$out/ref"
./hgb "$file" -o "$out/hgb"
spinel "$file" -o "$out/spinel"
for exe in hgb spinel; do
  "$out/$exe" > "$out/$exe.out"
  cmp "$out/ref" "$out/$exe.out"
done
hyperfine -N --warmup 3 --runs 15 "$out/hgb" "$out/spinel"
./hgb "$file" > "$out/main.blood"
printf 'Package { name: "program", entry: "program.main" }\n' > "$out/package.blood"
(cd "$out" && blood build program.main --target wasm32-wasip1 -o hgb.wasm)
spinel --target=wasm32-wasi "$file" -o "$out/spinel.wasm"
for exe in hgb spinel; do
  node -e 'const {WASI}=require("node:wasi"), w=new WASI({version:"preview1",args:["app"]});
    const mod=new WebAssembly.Module(require("node:fs").readFileSync(process.argv[1]));
    process.exitCode=w.start(new WebAssembly.Instance(mod,w.getImportObject()))' \
    "$out/$exe.wasm" > "$out/$exe.wasi"
  cmp "$out/ref" "$out/$exe.wasi"
done
```

For WASI timing keep `mod` outside the timer, create `w` inside it, use a pre-opened `/dev/null` descriptor for `stdout` and check each exit code. Do not compare timings for a failed module. Run `examples/fib.rb` and `examples/typed.rb` as additional hgb WASI checks for multiple lines, booleans, strings and aliased arrays.
