# Compiler source map

All files declare `namespace hgb` and belong to the root `hgb` package (`package.blood`). Folders organize pipeline stages; they are not separate packages. Blood unit tests live beside their subject as `*_tests.blood`.

| Folder | Role |
| --- | --- |
| `syntax/` | `lexer.blood`, `parser.blood`, `parser_expression.blood`, `parser_statement.blood`, `parser_program.blood` — tokens, AST, Ruby parser |
| `check/` | `infer.blood`, `infer_builtins.blood`, `infer_statements.blood`, `features.blood`, `poly.blood`, `visitor.blood`, `threads.blood` — type inference and analyses |
| `passes/` | `optimize.blood` and loop/array/value/text optimization passes |
| `runtime/` | `runtime.blood`, `evaluate.blood`, `evaluate_expression.blood`, `blocks.blood`, loop/reduction support, `visitor_runtime.blood`, `rack.blood` |
| `emit/` | `compiler.blood` facade, `compiler_analysis.blood`, `compiler_expr.blood`, `compiler_calls.blood`, `compiler_statements.blood`, `compiler_functions.blood`, primitive/collection/string/numeric support, `batch.blood`, `host.blood`, `compiler_tests.blood` |
| `verify/` | folding/array verification models (`model.blood`, `array_model.blood`), Rails lifecycle and worker checks |
| `profile/` | profile model, emission, and self-contained runtime builds |
| `drive/` | CLI modes: `inspect`, `compat`, `project`, `rails`, `targets`, `native_cache` |
| root | `main.blood` CLI entry |

`profile/profile_build.blood` contains the explicit list of runtime source paths copied into temporary profile builds. Keep it synchronized with moves in `syntax/`, `check/`, `passes/`, `runtime/`, `emit/`, and `profile/`.
