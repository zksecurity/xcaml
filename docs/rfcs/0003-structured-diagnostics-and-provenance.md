# RFC 0003: Structured Diagnostics, Constraint Provenance, and AI-Agent Tooling

- **Status:** Accepted (Implemented in v0.1)
- **Area:** Compiler Diagnostics / Developer Experience

## Problem

Traditional compiler error messages are unstructured text printed to `stderr`. While OCaml's error messages have improved over the years, they:
- Lack stable error codes and extended explanations (`xcaml explain E0012`),
- Report OCaml-internal syntax and types rather than XCaml concepts,
- Do not point back to the constraining operation inside a function when an inferred parameter type clashes at a call site,
- Lack a stable JSON schema and machine-applicable fix metadata for AI coding agents and IDEs.

## Proposed Solution

1. **First-class `Xcaml_diag.t` representation:**
   - Stable error/warning codes (`E0001`–`E0099`, `W0001`–`W0099`).
   - Multiple labeled source spans (`primary` with `^^^^`, `secondary` with `----`) across lines and files.
   - Contextual `notes`, actionable `helps`, and typed `suggestions` with `Applicability` (`machine_applicable`, `maybe_incorrect`, `has_placeholders`, `unspecified`).
   - Dual renderers: Rust/Elm-style human terminal renderer and versioned deterministic JSON renderer (`--json`).
2. **Direct typed exception & warning interception:**
   - Because `xcaml` invokes `Typemod.type_implementation` in-process, `Xcaml_diag` inspects `Typecore.Error`, `Env.Error`, `Typetexp.Error`, `Typedecl.Error`, `Typemod.Error`, `Errortrace.unification_error`, and `Warnings.t` directly — never regex-parsing OCaml's printed stderr.
3. **Constraint provenance (`Xcaml_provenance`):**
   - Indexes function definitions, parameter spans, call sites, and local constraints (type annotations, operators, conditionals, record field accesses).
   - When an argument fails unification at `double("hello")`, `Xcaml_provenance` attaches a secondary span pointing to `x * 2` inside `double` explaining *why* `x` must be `Int`.
4. **Semantic CLI queries for AI agents:**
   - `xcaml check --json`, `xcaml build --json`, `xcaml test --json`
   - `xcaml type-of <file>:<line>:<col>`
   - `xcaml symbols <file>`
   - `xcaml explain <CODE>`

## Implementation Implications

- Every diagnostic code added to `xcaml_diag.ml` must include an explanation entry in `explain_code` and a snapshot test under `xcaml/tests/snapshots/`.
- Longer-term, OCaml's `typing/ctype.ml` can be extended with optional provenance annotations on `Types.type_expr` for multi-hop interprocedural constraint chains.
