# XCaml Design Document

## Core Philosophy

XCaml is a statically typed, garbage-collected, native ML-family programming language designed to feel immediately legible to programmers from Rust, TypeScript, Go, or Gleam while preserving the deep strengths of OCaml.

Guiding principles:

1. **Make easy things obvious, difficult things possible, and incorrect things easy to understand and fix.**
2. **Explicit over surprising:** Parenthesized calls, explicit imports, private-by-default visibility, no accidental partial application, no whitespace-application ambiguities.
3. **One canonical way:** Curly-brace blocks, `fn` declarations, `let` bindings, `match` expressions, `type` definitions, and one formatter (`xcaml fmt`).
4. **Preserve ML's soul:** Hindley–Milner type inference, algebraic data types, exhaustive pattern matching, immutable bindings by default, closures, modules, and native performance with GC — **no Rust ownership, borrowing, or lifetimes**.
5. **Treat AI coding agents as first-class users:** Deterministic JSON diagnostics, stable error codes, machine-applicable fixes, and semantic CLI queries (`type-of`, `symbols`) reduce agent repair loops and hallucinations.

## Key Design Decisions

### Syntax Inspired by Rust & Gleam, Semantics from OCaml

| Concept | OCaml | XCaml | Rationale |
|---|---|---|---|
| Function declaration | `let rec f x y = ...` | `fn f(x, y) { ... }` | Familiar, unambiguous; recursion auto-detected |
| Function call | `f x y` | `f(x, y)` | Eliminates precedence bugs & accidental currying |
| Closure / partial app | `fun x -> add x 1` | `(x) => add(x, 1)` | Explicit partial application; concise lambda syntax |
| Record type | `type account = { name: string; balance: int }` | `pub type Account = { name: String, balance: Int };` | PascalCase types, comma-separated, trailing commas OK |
| Record update | `{ account with balance = x }` | `{ ...account, balance: x }` | Universally familiar spread syntax |
| Algebraic data type | `type err = A \| B of int` | `pub type Err = \| A \| B(Int);` | Constructor payloads use parenthesized syntax |
| Pattern matching | `match x with Ok y -> ...` | `match x { Ok(y) => ..., }` | Delimited braces avoid nested-match ambiguity |
| String concatenation | `a ^ b` | `a ++ b` | Avoids confusion with XOR (`^`) |
| Visibility | Public by default, `.mli` hides | Private by default, `pub` exports | No mandatory `.mli` boilerplate |
| Modules | Flat capitalized filenames | Directory-based `crate::crypto::hash` | Scales cleanly; discoverable by filesystem |

### Features Deliberately Omitted from XCaml

- **Classes, objects, and inheritance:** Algebraic data types, records, closures, and modules cover these domains cleanly without OO complexity.
- **Whitespace function application & accidental partial application:** Replaced by parenthesized calls and explicit closures `(x) => f(x, 1)`.
- **Unrestricted custom operator definitions:** Fixed, readable operator table prevents unreadable DSLs and parser ambiguities.
- **Mandatory `.mli` interface files:** Visibility is expressed inline with `pub`.

### Features Deferred for Dedicated RFCs

- Unified arithmetic (`+` across `Int`/`Float`/`Int64`) and fixed-width integer types (`Int64`, `UInt64`, `UInt32`)
- Surface syntax for OCaml 5 effect handlers (`effect`, `perform`, `handle`) and multicore `std::sync`
- Ergonomic functor syntax and first-class modules
- Mutually recursive module files (strongly connected components)
- Polymorphic variants / labeled & optional arguments (to be evaluated carefully before deciding)
