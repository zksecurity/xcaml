# XCaml v0.1 Language Specification

This document describes the concrete syntax and semantics implemented in XCaml v0.1.

## 1. Lexical Structure

- **Source files:** UTF-8 text with `.xc` extension.
- **Comments:**
  - Line comments: `// ...` to end of line
  - Doc comments: `/// ...` to end of line
  - Block comments: `/* ... */` (arbitrarily nestable)
- **Identifiers:**
  - Lowercase identifiers (`[a-z_][a-zA-Z0-9_]*`): values, functions, variables, record fields, module names.
  - Uppercase identifiers (`[A-Z][a-zA-Z0-9_]*`): type names, type parameters, ADT constructors.
- **Keywords:** `use`, `pub`, `fn`, `type`, `let`, `mut`, `if`, `else`, `match`, `while`, `true`, `false`, `as`, `crate`, `std`.
- **Literals:**
  - Integer: `0`, `42`, `1_000_000`, `0xff`, `0b1010` (`Int`)
  - Float: `3.14`, `1.0e-5` (`Float`)
  - String: `"hello\nworld"` with escapes `\n`, `\r`, `\t`, `\\`, `\"`, `\'`, `\0` (`String`)
  - Char: `'a'`, `'\n'` (`Char`)
  - Bool: `true`, `false` (`Bool`)
  - Unit: `()` (`Unit`)

## 2. Top-Level Items

```ebnf
program     ::= item* EOF

item        ::= use_decl
              | attr* vis? fn_decl
              | vis? type_decl
              | vis? let_decl

vis         ::= "pub"
attr        ::= "#" "[" ident "]"

use_decl    ::= "use" path_segment ("::" path_segment)* use_tail? ";"
use_tail    ::= "as" ident
              | "::" "{" ident_or_upper ("," ident_or_upper)* ","? "}"

type_decl   ::= "type" UIdent type_params? "=" type_rhs ";"
type_params ::= "<" UIdent ("," UIdent)* ","? ">"
type_rhs    ::= "{" field_decl ("," field_decl)* ","? "}"
              | "|"? variant_ctor ("|" variant_ctor)*
              | type_expr
field_decl  ::= "mut"? ident ":" type_expr
variant_ctor::= UIdent ("(" type_expr ("," type_expr)* ","? ")")?

fn_decl     ::= "fn" ident type_params? "(" param_list? ")" ("->" type_expr)? block
param       ::= pattern (":" type_expr)?

let_decl    ::= "let" pattern (":" type_expr)? "=" expr ";"
```

## 3. Types

- Built-in types: `Int`, `Float`, `String`, `Bool`, `Char`, `Unit`, `Bytes`, `Int64`, `Int32`.
- Generic built-ins: `List<T>`, `Array<T>`, `Option<T>`, `Result<T, E>`, `Ref<T>`.
- Tuple types: `(T1, T2, ...)`.
- Function types: `fn(T1, T2) -> R`, `fn() -> R`.
- Wildcard type: `_`.
- Qualified types: `account::Account`, `crate::account::Account`.

## 4. Expressions & Precedence

From lowest to highest precedence:

1. Assignment: `ident = expr`, `expr.field = expr` (for `let mut` / `mut` record fields)
2. Pipe (left-assoc): `|>` (`x |> f` lowers to `f(x)`)
3. Logical OR (left-assoc): `||`
4. Logical AND (left-assoc): `&&`
5. Comparison (non-assoc/left): `==`, `!=`, `<`, `<=`, `>`, `>=`
6. String concat (right-assoc): `++`
7. Additive (left-assoc): `+`, `-`, `+.`, `-.`
8. Multiplicative (left-assoc): `*`, `/`, `%`, `*.`, `/.`
9. Unary prefix: `-expr`, `-.expr`, `!expr`
10. Postfix: function call `expr(arg1, arg2, ...)`, field access `expr.field`
11. Primary:
    - Literals, identifiers, qualified paths (`mod::item`, `Mod::Ctor`)
    - Parenthesized expression `(expr)`, tuple `(e1, e2, ...)`, unit `()`
    - Closure: `() => expr`, `(p1, p2) => expr`, `(p1: T1) -> R => expr`
    - List literal: `[]`, `[e1, e2, ...]`
    - Record literal & update: `{ a: 1, b }`, `{ ...base, balance: 900 }`
    - Block expression: `{ stmt*; expr? }`
    - Conditional: `if cond { ... } else if ... { ... } else { ... }`
    - Pattern match: `match scrutinee { pat (if guard)? => expr, ... }`
    - While loop: `while cond { ... }`

## 5. Semantics

- **Evaluation order:** Call-by-value; blocks execute statements sequentially from top to bottom.
- **Automatic recursion:** Top-level and local `fn` declarations automatically detect self-recursion and mutual recursion (via Tarjan SCC analysis on contiguous `fn` groups) without requiring a `rec` keyword.
- **Explicit arity:** Functions of arity `k` require exactly `k` arguments at call sites. Partial application is written explicitly with closures: `(x) => add(x, 1)`.
- **Exhaustiveness:** `match` expressions are checked by OCaml's exhaustiveness and redundancy checker; non-exhaustive matches emit diagnostic `W0001` (or error in strict mode) and unreachable arms emit `W0002`.
- **Entry point:** In an executable crate (`src/main.xc`), `fn main()` is automatically invoked at program startup.
- **Tests:** Functions annotated with `#[test]` are collected by `xcaml test` and executed in a generated native test runner.
