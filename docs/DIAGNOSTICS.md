# XCaml Compiler Diagnostics

Compiler diagnostics are a first-class subsystem of XCaml, modeled after `rustc` (`rustc_errors` / `MultiSpan`) and Elm.

## Diagnostic Data Model

Every diagnostic emitted by XCaml is represented by `Xcaml_diag.t`:

- **`code`** (`string option`): Stable identifier (`E0001`–`E0099`, `W0001`–`W0099`).
- **`severity`**: `Error | Warning | Note | Help`.
- **`message`**: Concise summary of what went wrong.
- **`spans`**: Ordered list of labeled source spans (`span_label`), each with:
  - `loc : Location.t` (file, start/end line & 1-based column, byte offsets)
  - `label : string`
  - `is_primary : bool` (`^^^^` for primary, `----` for secondary)
- **`notes`**: Contextual explanation lines (`= note: ...`).
- **`helps`**: Actionable guidance lines (`= help: ...`).
- **`suggestions`**: Structured machine-applicable code replacements:
  - `loc : Location.t`
  - `message : string`
  - `replacement : string`
  - `applicability : Machine_applicable | Maybe_incorrect | Has_placeholders | Unspecified`

## Error Code Registry (v0.1)

| Code | Category | Meaning |
|---|---|---|
| `E0001` | Lexing | Lexical error (unterminated string/comment, invalid character/escape) |
| `E0002` | Syntax | Syntax error (unexpected token, missing delimiter, unclosed brace/paren) |
| `E0010` | Name Resolution | Undefined variable or function (with edit-distance suggestions) |
| `E0011` | Name Resolution | Undefined type, constructor, or module |
| `E0012` | Type Checking | Incompatible type / argument type mismatch (with constraint provenance) |
| `E0013` | Type Checking | Wrong number of function arguments (arity mismatch) |
| `E0014` | Type Checking | Attempt to call a non-function value |
| `E0015` | Type Checking | Record field error (unknown field, missing fields, non-record field access) |
| `E0016` | Type Checking | Constructor argument count mismatch |
| `E0017` | Type Checking | Branch / condition type mismatch (`if` condition or `else` branch) |
| `E0018` | Type Checking | Infinite / recursive type (occurs check failure) |
| `E0019` | Type Checking | Immutable binding or field cannot be mutated |
| `E0020` | Visibility | Private definition is not accessible from outside its module |
| `E0021` | Modules | Unresolved `use` import or missing module file |
| `E0030` | Modules | Circular module dependency detected |
| `E0040` | Manifest | Invalid or missing `xcaml.toml` project manifest |
| `E0099` | Compiler | Other OCaml typechecker or backend error |
| `W0001` | Pattern Matching | Non-exhaustive `match` expression |
| `W0002` | Pattern Matching | Unreachable / redundant `match` arm |
| `W0003` | Unused | Unused variable or binding |

Run `xcaml explain <CODE>` for full explanations and before/after examples.

## Constraint Provenance

When a type error occurs inside a function call such as `double("hello")`, `Xcaml_provenance` inspects the AST and function definition index to locate *why* the parameter was constrained to its expected type:

- Explicit parameter type annotation (`x: Int`)
- Arithmetic / boolean / string operator use on the parameter (`x * 2` constrains `x : Int`)
- Conditional use (`if x { ... }` constrains `x : Bool`)
- Record field access (`x.balance` constrains `x` to the record type)

This produces multi-span output showing both the constraining operation in the function definition and the mismatched argument at the call site.

## JSON Schema (`--json`)

All commands supporting `--json` (`check`, `build`, `test`) emit deterministic JSON:

```json
{
  "schema_version": 1,
  "ok": false,
  "diagnostics": [
    {
      "code": "E0012",
      "severity": "error",
      "message": "incompatible argument type",
      "spans": [
        {
          "file": "src/main.xc",
          "line_start": 6,
          "col_start": 12,
          "line_end": 6,
          "col_end": 19,
          "label": "expected Int, found String",
          "primary": true
        }
      ],
      "notes": ["run `xcaml explain E0012` for more information"],
      "helps": ["pass an Int to double()"],
      "suggestions": []
    }
  ]
}
```
