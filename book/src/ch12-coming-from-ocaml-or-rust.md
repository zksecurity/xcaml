# 12. Coming from OCaml or Rust

## From OCaml to XCaml

| OCaml | XCaml | Notes |
|---|---|---|
| `let f x y = x + y` | `fn f(x, y) { x + y }` | Parentheses required; strict arity |
| `let rec fib n = ...` | `fn fib(n) { ... }` | Recursion & mutual recursion auto-detected |
| `f x y` | `f(x, y)` | No whitespace application |
| `fun x -> add x 1` | `(x) => add(x, 1)` | Explicit partial application |
| `x +. y` | `x + y` | Unified arithmetic across `Int`/`Float`/`Int64`/`UInt64`/`UInt32` |
| `a ^ b` | `a ++ b` | String concatenation |
| `{ r with x = 1 }` | `{ ...r, x: 1 }` | Spread record update |
| `Error e` | `Err(e)` | `Result<T, E>` uses `Ok` / `Err` |
| `.mli` files | `pub` keyword | Private by default, no mandatory `.mli` |
| `opam` + `dune` | `xcamlup` + `xcaml` | Single cohesive toolchain |

## From Rust to XCaml

| Rust | XCaml | Notes |
|---|---|---|
| Borrow checker & lifetimes | Garbage collector (OCaml 5.5) | No `&'a mut`, no `.clone()` fighting |
| `struct Foo { ... }` / `enum Bar { ... }` | `type Foo = { ... };` / `type Bar = \| ...;` | Unified `type` declarations |
| Required `fn` type signatures | Optional (full Hindley–Milner inference) | Annotate when you want documentation |
| `async` / `await` | `effect` / `perform` / `handle` | Native algebraic effects, no function coloring |
| `rustup` / `cargo` / `clippy` / `rustfmt` | `xcamlup` / `xcaml` / `xcaml lint` / `xcaml fmt` | Same Cargo directory conventions (`src/lib.xc`, `src/main.xc`, `src/bin/`, `examples/`, `tests/`) |
