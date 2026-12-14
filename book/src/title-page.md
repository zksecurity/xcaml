# The XCaml Programming Language

Welcome to **The XCaml Book** — the complete guide to writing fast, readable, statically typed native software in **XCaml**.

XCaml is a modern ML-family programming language built on a fork of the **OCaml 5.5.2** native compiler. It brings together:

- **OCaml's** Hindley–Milner type inference, algebraic data types, exhaustive pattern matching, native code generation, generational garbage collector, algebraic effect handlers, and multicore runtime.
- **Rust's** approachable syntax, Cargo-style project layout, multi-span compiler diagnostics, toolchain manager (`xcamlup`), formatter (`xcaml fmt`), linter (`xcaml lint`), and auto-fixer (`xcaml fix`).
- **Go's** batteries-included standard library philosophy — written in XCaml itself (`std::json`, `std::encoding`, `std::path`, `std::fs`, `std::net`, `std::process`, `std::time`, `std::sync`, and more).
- **Gleam's** clarity and opinionated simplicity — one canonical way to do common things.

> **Philosophy:** Make easy things obvious, difficult things possible, and incorrect things easy to understand and fix.

## Who This Book Is For

- **Rust developers** who love Cargo, `match`, `Result`, and clear compiler errors, and want a garbage-collected native language with full type inference and zero borrow-checker ceremony.
- **OCaml developers** who love ML semantics and OCaml 5's multicore/effects runtime, and want modern syntax, strict function arity, directory modules without `.mli` boilerplate, and batteries-included tooling.
- **Go / TypeScript / Python developers** looking for a compiled, sound, expressive language that feels productive on day one.
- **AI coding agents** and engineers building agent-friendly codebases with deterministic `--json` diagnostics, `type-of`, `symbols`, and `xcaml fix`.
