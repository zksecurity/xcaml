# XCaml

**XCaml** is a modern, native, statically typed, garbage-collected ML-family programming language built on a fork of the **OCaml 5.5.2** compiler.

XCaml combines:

- **OCaml's** Hindley–Milner type inference, algebraic data types, exhaustive pattern matching, native x86-64/ARM64 code generation, garbage collector, and multicore runtime.
- **Rust's** readable syntax ergonomics, multi-span compiler diagnostics, directory-based module organization, and cohesive Cargo-style CLI (`xcaml`).
- **Gleam's** simplicity, opinionated design, and predictable defaults.
- **First-class AI coding agent ergonomics** via deterministic JSON diagnostics, semantic queries (`type-of`, `symbols`), and machine-applicable fixes.

> **Philosophy:** Make easy things obvious, difficult things possible, and incorrect things easy to understand and fix.

## Example

```rust
use crate::account;

fn main() {
    let acc = {
        name: "Alice",
        balance: 1000,
    };

    match account::withdraw(acc, 100) {
        Ok(updated) => println("New balance: " ++ int_to_string(updated.balance)),
        Err(account::InsufficientFunds) => println("Insufficient funds"),
        Err(account::InvalidSignature) => println("Invalid signature"),
    }
}
```

## Quick Start

### Build the compiler fork and XCaml toolchain

```bash
# 1. Configure and build the underlying OCaml 5.5.2 compiler (with compiler-libs)
./configure --prefix="$(pwd)/_install"
make -j"$(nproc)"
make install

# 2. Build the XCaml compiler, prelude, and unified CLI
make -C xcaml

# 3. Run XCaml test suite (unit, parser, typechecker, diagnostics snapshots, e2e, CLI)
make -C xcaml test
```

### Use the `xcaml` CLI

```bash
# Create a new project
./_install/bin/xcaml new hello
cd hello

# Typecheck, build native binary, run, and test
../_install/bin/xcaml check
../_install/bin/xcaml build
../_install/bin/xcaml run
../_install/bin/xcaml test

# Machine-readable tooling for AI coding agents and editors
../_install/bin/xcaml check --json
../_install/bin/xcaml type-of src/main.xc:4:9
../_install/bin/xcaml symbols src/main.xc
../_install/bin/xcaml explain E0012
```

## Documentation

- [AGENTS.md](AGENTS.md) — Guide for AI coding agents and contributors working on XCaml
- [ROADMAP.md](ROADMAP.md) — Milestone plan and current implementation status
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — OCaml 5.5.2 compiler internals and XCaml subsystems
- [docs/DESIGN.md](docs/DESIGN.md) — Language philosophy and design rationale
- [docs/LANGUAGE_SPEC.md](docs/LANGUAGE_SPEC.md) — XCaml v0.1 syntax and semantics specification
- [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md) — Structured diagnostics, error codes, and provenance
- [docs/UPSTREAM.md](docs/UPSTREAM.md) — Upstream OCaml history, licensing, and sync strategy
- [docs/rfcs/](docs/rfcs/) — Numbered RFCs for consequential design decisions

## License

XCaml is forked from OCaml 5.5.2 and preserves upstream Git history and copyright notices.
The underlying OCaml Core System is distributed under the **GNU Lesser General Public License (LGPL) version 2.1 with the OCaml linking exception** (see [LICENSE](LICENSE)). All original XCaml additions follow the same license terms to ensure seamless linking and distribution.
