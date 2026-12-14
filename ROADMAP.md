# XCaml Roadmap

This roadmap tracks progress against the bootstrap milestones defined for XCaml.

## Milestone 0 — Establish the Fork (Completed)

- [x] Fork latest stable OCaml compiler (`5.5.2`, commit `c7b6787eb`) preserving full upstream Git history and LGPL-2.1-with-linking-exception license
- [x] Establish reproducible local build (`./configure --prefix=... && make -j && make install`)
- [x] Verify upstream OCaml test suites pass (`basic`, `effects`, `compiler-libs`, `ast-invariants`, `typing-misc`, `parallel`)
- [x] Study and document OCaml compiler architecture and XCaml extension points (`docs/ARCHITECTURE.md`)
- [x] Create project documentation (`README.md`, `AGENTS.md`, `ROADMAP.md`, `docs/DESIGN.md`, `docs/LANGUAGE_SPEC.md`, `docs/DIAGNOSTICS.md`, `docs/UPSTREAM.md`, RFCs 0001–0003)
- [x] Establish CI workflow (`.github/workflows/xcaml-ci.yml`)

## Milestone 1 — XCaml Syntax & Native Compilation (In Progress / v0.1 Core Implemented)

- [x] Hand-written lexer (`xcaml_lexer.ml`) and recursive-descent/Pratt parser (`xcaml_parser.ml`) with exact spans and syntax error recovery
- [x] Surface AST (`xcaml_ast.ml`) and lowering to OCaml 5.5.2 `Parsetree` (`xcaml_lower.ml`)
- [x] Functions with parenthesized declarations and calls, multiple parameters, 0-arg functions, closures `(x) => ...`, automatic recursion & mutual-recursion SCC detection
- [x] Explicit arity enforcement via nominal uncurried packs (zero accidental partial application)
- [x] Local bindings (`let`, `let mut`, pattern destructuring), blocks, conditionals, `while` loops
- [x] Integers, floats, booleans, strings, chars, lists, tuples, records, functional record update (`{ ...r, f: v }`), mutable record fields
- [x] Algebraic data types (variants with payloads), generic type parameters `<T, E>`, exhaustive pattern matching with guards
- [x] In-process native compilation via OCaml `Typemod` + `Optcompile` + `Asmlink` producing standalone native executables
- [x] Effect handlers surface syntax (`effect`, `perform`, `handle`, `continue`) lowered directly to OCaml 5.5 native effects
- [x] Multicore concurrency (`std::sync::{spawn, join, atomic_*, mutex_*}`) backed by OCaml 5.5 `Domain`, `Atomic`, `Mutex`
- [x] Unified arithmetic (`+`, `-`, `*`, `/`, `%`, comparisons) across `Int`, `Float`, `Int64`, `UInt64`, `UInt32` + safe conversions (`std::convert`)
- [ ] First-class functors with ergonomic XCaml syntax

## Milestone 2 — First-Class Compiler Diagnostics (In Progress / v0.1 Core Implemented)

- [x] Structured diagnostic IR (`xcaml_diag.ml`): stable error codes (`E0001`–`E0099`, `W0001`–`W0099`), severity, multi-span primary/secondary labels, notes, help, structured suggestions with applicability
- [x] Human-readable Rust/Elm-style terminal renderer with multi-line gutter and underline spans
- [x] Deterministic JSON output (`--json`) for AI agents and tooling
- [x] `xcaml explain <CODE>` extended error documentation
- [x] Direct structured interception of OCaml `Typecore.Error`, `Env.Error`, `Typetexp.Error`, `Typedecl.Error`, and `Warnings` (non-exhaustive match, unreachable pattern)
- [x] Function arity mismatch diagnostics (`E0013`) and XCaml-syntax type pretty-printing (`xcaml_type_print.ml`)
- [x] Initial constraint provenance tracking (`xcaml_provenance.ml`) pointing back to why a parameter's type was inferred (e.g. `x * 2` constrains `x : Int`)
- [x] Diagnostic snapshot test suite
- [ ] Deep unification provenance inside OCaml `typing/ctype.ml` for multi-hop constraint chains
- [ ] Multi-error recovery across independent type-checking items in a module

## Milestone 3 — Projects & Directory-Based Modules (In Progress / v0.1 Core Implemented)

- [x] `.xc` source files and `xcaml.toml` project manifest
- [x] Directory-based module discovery (`src/main.xc`, `src/account.xc`, `src/crypto/hash.xc`)
- [x] Explicit `use crate::...` and `use std::...` imports
- [x] Automatic topological dependency ordering & circular module dependency diagnostics (`E0030`)
- [x] Private-by-default visibility with `pub` export enforcement (`E0020`) and no mandatory `.mli` files
- [x] Library (`src/lib.xc` crate root) + executable (`src/main.xc`, `src/bin/*.xc`) + `examples/*.xc` + `tests/*.xc` Cargo conventions
- [ ] Nested package workspaces and external dependency crates

## Milestone 4 — Developer Experience & Unified CLI (Completed Core)

- [x] `xcamlup` toolchain manager (`show`, `default`, `toolchain link/install/list/uninstall`, `override set/unset`, `xcaml-toolchain.toml`, `scripts/install.sh`)
- [x] `xcaml new [--lib] <name>` / `xcaml init [--lib]`
- [x] `xcaml build [--release] [--bin] [--example]`
- [x] `xcaml run [--release] [--bin] [--example]`
- [x] `xcaml check [--deny-warnings] [--json]`
- [x] `xcaml test [--json]` (discovers `#[test]` functions and `tests/*.xc`)
- [x] `xcaml fmt [--check]` (canonical comment-preserving formatter)
- [x] `xcaml lint [--deny-warnings] [--json]` & `xcaml fix [--dry-run] [--json]` (Clippy-style lints `L0001`–`L0008` + machine-applicable fixes)
- [x] `xcaml explain <code>` (supports `E*`, `W*`, and `L*` codes)
- [x] AI-agent semantic commands: `xcaml type-of <file>:<line>:<col>`, `xcaml symbols <file>`
- [x] Landing website (`website/index.html`) + **The XCaml Book** (`book/` + `website/book/index.html`) + GitHub Pages & Release packaging workflows
- [ ] `xcaml doc`, `xcaml bench`, `xcaml repl`

## Milestone 5 — Ecosystem (In Progress)

- [x] Batteries-included `std::*` standard library written in pure XCaml (`stdlib/<category>/*.xc`, **45 hierarchical modules** across 13 Go & Rust–inspired namespaces: `core/{option,result,convert,iter}`, `collections/{list,vec,hashmap,hashset,deque,heap}`, `crypto/{sha256,aes,chacha,hash}`, `encoding/{json,csv,codec,bytes}`, `compress`, `archive`, `net/{tcp,http,url}`, `text/{string,fmt,regex,template,utf8,html}`, `io/{io,bufio,fs,path}`, `os/{env,process,flag,log,time}`, `sync/{sync,chan,context}`, `math/{math,rand,sort}`, `testing`; RFC 0005)
- [ ] Dependency resolution & `xcaml.lock` (reusing opam/0install solver infrastructure)
- [ ] OCaml library FFI/interoperability bridge
- [ ] Language Server (`xcaml lsp`) with hover, completion, go-to-definition, references, inlay hints
- [ ] AI coding agent benchmark suite comparing XCaml vs OCaml
