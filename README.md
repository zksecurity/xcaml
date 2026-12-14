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

### Install via `xcamlup` (rustup-style toolchain manager)

```bash
curl -fsSL https://raw.githubusercontent.com/zksecurity/xcaml/main/scripts/install.sh | sh
export PATH="$HOME/.xcaml/bin:$PATH"
xcamlup show
```

### Build from Source

```bash
# 1. Configure and build the underlying OCaml 5.5.2 compiler (with compiler-libs)
./configure --prefix="$(pwd)/_install"
make -j"$(nproc)"
make install

# 2. Build the XCaml compiler, prelude, unified CLI, and xcamlup
make -C xcaml

# 3. Link your local build with xcamlup (optional)
./_install/bin/xcamlup toolchain link local-dev ./_install

# 4. Run XCaml test suite (30 tests: parser, typing, effects, multicore, snapshots, e2e, lint/fix, CLI, xcamlup)
make -C xcaml test
```

### Use the `xcaml` CLI

```bash
# Create a new binary or library project (Cargo conventions: src/main.xc, src/lib.xc, src/bin/, examples/, tests/)
xcaml new hello          # or: xcaml new --lib mylib
cd hello

# Typecheck, format, lint, auto-fix, build native binary, run, and test
xcaml check
xcaml fmt
xcaml lint --deny-warnings
xcaml fix
xcaml build --release
xcaml run                # or: xcaml run --bin <name> / xcaml run --example <name>
xcaml test

# Machine-readable tooling for AI coding agents and editors
xcaml check --json
xcaml lint --json
xcaml fix --json
xcaml type-of src/main.xc:4:9
xcaml symbols src/main.xc
xcaml explain E0012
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
