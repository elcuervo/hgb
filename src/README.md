# Compiler source map

Start at [`main.blood`](main.blood) for CLI dispatch or [`emit/compiler.blood`](emit/compiler.blood) for compilation. See [Architecture](../docs/architecture.md) for the pipeline and runtime modes.

All stages share the root `hgb` package and `namespace hgb`. Use snake_case filenames and place [Blood unit tests](../docs/testing.md#blood-unit-tests) beside their subject as `*_tests.blood`.

| Folder | Role |
| --- | --- |
| [`syntax/`](syntax/) | Tokens in `lexer.blood`; AST and parser in `parser.blood`, `parser_expression.blood`, `parser_statement.blood`, `parser_program.blood` |
| [`check/`](check/) | Type inference in `infer.blood`, `infer_builtins.blood`, `infer_statements.blood`; analyses in `features.blood`, `poly.blood`, `visitor.blood`, `threads.blood` |
| [`passes/`](passes/) | `optimize.blood` and loop, array, value and text optimization passes |
| [`emit/`](emit/) | `compiler.blood` and its analysis, expression, call, statement and function emitters; built-in support, `batch.blood`, `host.blood` |
| [`runtime/`](runtime/) | Interpreter in `evaluate.blood`, `evaluate_expression.blood`, `blocks.blood`; runtime values, loops, reductions, visitors and Rack |
| [`verify/`](verify/) | Folding and array models (`model.blood`, `array_model.blood`), Rails lifecycle and worker checks |
| [`profile/`](profile/) | Profile model, emission and self-contained runtime builds |
| [`drive/`](drive/) | CLI drivers: `hirb`, `inspect`, `compat`, `project`, `rails`, `targets`, `native_cache` |

[`profile/profile_build.blood`](profile/profile_build.blood) lists the sources copied into temporary profile builds. Keep this allowlist synchronized with moves in `syntax/`, `check/`, `passes/`, `runtime/`, `emit/`, and `profile/`.
