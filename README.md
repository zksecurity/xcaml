# XCaml

**ML type inference. Rust ergonomics. Go-style batteries included. Native speed.**

**XCaml** is an independent, statically typed, garbage-collected functional programming language built on a direct fork of the **OCaml 5.5.2** compiler. It compiles `.xc` source files **in-process** through OCaml's type checker, optimizer, native x86-64/ARM64 code generator, and multicore runtime — never string-transpiling and never requiring a borrow checker.

- **OCaml 5.5.2 at the core** — Hindley–Milner type inference, algebraic data types, exhaustive pattern matching, native algebraic effect handlers, multicore `Domain`s, and a battle-tested GC.
- **Rust-grade ergonomics** — parenthesized calls with strict arity (zero accidental partial application), private-by-default directory modules, Cargo project conventions (`src/lib.xc`, `src/main.xc`, `src/bin/`, `examples/`, `tests/`), `xcamlup` toolchain manager, built-in `xcaml fmt` / `xcaml lint` / `xcaml fix`, and multi-span provenance diagnostics.
- **Go-style batteries-included standard library — written in XCaml itself** — 18 `std::*` modules in [`xcaml/stdlib/`](xcaml/stdlib/) compiled with `xcamlc` into native code: JSON, Hex/Base64, paths, filesystem, processes, TCP sockets + HTTP/1.1 GET, time, env, collections, and multicore sync.
- **First-class AI coding agent UX** — deterministic `--json` diagnostics, machine-applicable `xcaml fix`, and semantic Typedtree queries (`xcaml type-of`, `xcaml symbols`, `xcaml explain`).

> **Read the Book:** [**The XCaml Programming Language**](book/src/SUMMARY.md) (12 chapters in [`book/`](book/) + interactive web reader at [`website/book/index.html`](website/book/index.html))  
> **Website:** [`website/index.html`](website/index.html) (auto-deployed via GitHub Pages)

---

## A Taste of XCaml

### Records, ADTs, Result & Strict Arity

```rust
use crate::crypto::hash;

pub type Account = {
    name: String,
    balance: Int,
};

pub type TransferError =
    | InsufficientFunds
    | InvalidSignature;

pub fn withdraw(acc: Account, amount: Int) -> Result<Account, TransferError> {
    if acc.balance < amount {
        Err(InsufficientFunds)
    } else {
        Ok({ ...acc, balance: acc.balance - amount })
    }
}

fn main() {
    let acc = { name: "Alice", balance: 1000 };
    match withdraw(acc, 100) {
        Ok(updated) => println("Balance: " ++ int_to_string(updated.balance)),
        Err(InsufficientFunds) => println("Insufficient funds"),
        Err(InvalidSignature) => println("Invalid signature"),
    }
}
```

### Native Algebraic Effects & Batteries-Included Stdlib

```rust
use std::json;
use std::encoding;

effect Ask() -> Int;

fn compute() -> Int {
    let x = perform(Ask());
    x * 2
}

fn main() {
    let answer = handle compute() {
        effect Ask(), k => continue(k, 21),
    };
    let doc = json::parse("{\"lang\":\"XCaml\",\"answer\":42}");
    match doc {
        Ok(val) => println(encoding::base64_encode(json::stringify(val))),
        Err(msg) => eprintln("parse error: " ++ msg),
    }
    println_int(answer);
}
```

### Multi-Span Compiler Diagnostics with Constraint Provenance

XCaml intercepts OCaml's typed AST and unification traces directly in-process to show **what** went wrong, **where**, **why** the type was inferred, and **how** to fix it:

```text
error[E0012]: incompatible argument type
 --> src/main.xc:6:12
  |
2 |     x * 2
  |     ----- x must be Int because of this operation
...
6 |     double("hello");
  |            ^^^^^^^ expected Int, found String
  |
  = help: pass a value of type Int to double()
  = note: run `xcaml explain E0012` for more information
```

---

## Quick Start

### Option 1: Install via `xcamlup` (rustup-style toolchain manager)

```bash
curl -fsSL https://raw.githubusercontent.com/zksecurity/xcaml/main/scripts/install.sh | sh
export PATH="$HOME/.xcaml/bin:$PATH"
xcamlup show
```

### Option 2: Build from Source

```bash
# 1. Configure and build the underlying OCaml 5.5.2 compiler (with compiler-libs)
./configure --prefix="$(pwd)/_install"
make -j"$(nproc)"
make install

# 2. Build xcamlc, xcaml, xcamlup, runtime prelude, and all 18 XCaml stdlib modules
make -C xcaml

# 3. Link your local build into xcamlup (optional)
./_install/bin/xcamlup toolchain link local-dev ./_install

# 4. Run the full XCaml test suite
make -C xcaml test
```

### Create, Run, Format, Lint, and Ship

```bash
xcaml new my-app           # or: xcaml new --lib my-lib
cd my-app

xcaml run                  # compile & execute native binary
xcaml test                 # discover #[test] functions and tests/*.xc
xcaml fmt                  # canonical, comment-preserving formatter
xcaml lint --deny-warnings # Clippy-style lints (L0001-L0008)
xcaml fix                  # apply machine-applicable fixes
xcaml build --release      # optimized native binary (-O2)
```

---

## Unified CLI (`xcaml` & `xcamlup`)

No Dune, no opam, no `.mli` files, no formatter config debates.

| Command | Purpose |
| --- | --- |
| `xcaml new [--lib] <name>` | Scaffold a Cargo-style binary or library project (`xcaml.toml`, `src/`, `tests/`) |
| `xcaml init [--lib]` | Initialize an XCaml project in the current directory |
| `xcaml build [--release] [--bin <n>] [--example <n>]` | Compile native binaries in topological module order |
| `xcaml run [--release] [--bin <n>] [--example <n>]` | Build and execute a binary or example |
| `xcaml check [--deny-warnings] [--json]` | Fast typecheck without native codegen |
| `xcaml test [--json]` | Discover & run `#[test]` functions and `tests/*.xc` |
| `xcaml fmt [--check]` | Format `.xc` files canonically while preserving comments |
| `xcaml lint [--deny-warnings] [--json]` | Run Clippy-style lint checks (`L0001`–`L0008`) |
| `xcaml fix [--dry-run] [--json]` | Automatically apply machine-applicable lint fixes |
| `xcaml explain <CODE>` | Show detailed documentation & examples for `E*`, `W*`, and `L*` codes |
| `xcaml type-of <file>:<line>:<col> [--json]` | Query the inferred XCaml type at a cursor position |
| `xcaml symbols <file> [--json]` | List typed definitions, visibility, and spans in a file |
| `xcamlup show / default / toolchain link / override` | Manage toolchains and per-project `xcaml-toolchain.toml` pins |

---

## Batteries-Included Standard Library (Written in XCaml)

XCaml uses a **two-tier standard library architecture** (see [RFC 0005](docs/rfcs/0005-batteries-included-stdlib-in-xcaml.md)):
1. **Tier 1 (`xcaml/runtime/xcaml_prelude.ml`)** — Minimal compiler runtime (arity packs `__xc_0..12`, core `Option`/`Result`/fixed-width integer representations, and thin OS/Unix/Domain primitives in `rt::*`).
2. **Tier 2 (`xcaml/stdlib/*.xc`)** — **18 cohesive `std::*` modules written directly in XCaml** and compiled by `xcamlc` into `xcaml_std.cmxa`:

| Module | What's Included |
| --- | --- |
| `std::option` | `is_some`, `is_none`, `unwrap_or`, `map`, `and_then`, `filter`, `ok_or` |
| `std::result` | `is_ok`, `is_err`, `unwrap_or`, `map`, `map_err`, `and_then`, `to_option` |
| `std::list` | `length`, `is_empty`, `head`, `tail`, `rev`, `append`, `concat`, `map`, `filter`, `flat_map`, `fold`, `for_each`, `any`, `all`, `find`, `contains`, `nth`, `sum`, `range`, `take`, `drop`, `zip`, `enumerate`, `sort`, `dedup` |
| `std::string` | `length`, `is_empty`, `trim`, `split`, `join`, `contains`, `starts_with`, `ends_with`, `index_of`, `replace`, `slice`, `repeat`, `pad_left`, `pad_right`, `to_upper`, `to_lower`, `lines`, `to_int`, `to_float` |
| `std::math` | `abs`, `min`, `max`, `clamp`, `pow`, `gcd`, `lcm`, `is_even`, `is_odd`, `sqrt`, `floor`, `ceil`, `sin`, `cos`, `log`, `exp`, `pi`, `e` |
| `std::convert` | Checked & infallible conversions across `Int`, `Int64`, `UInt64`, `UInt32`, `Float`, `String` |
| `std::path` | `join`, `basename`, `dirname`, `extension`, `is_absolute`, `normalize` |
| `std::encoding` | Pure-XCaml `hex_encode`/`hex_decode`, RFC 4648 `base64_encode`/`base64_decode` |
| `std::json` | Pure-XCaml recursive-descent `parse`, `stringify`, `Json` ADT (`JNull`, `JBool`, `JNumber`, `JString`, `JArray`, `JObject`), `get`, `as_string`, `as_number`, `as_bool`, `as_array` |
| `std::collections` | Mutable `HashMap` (`map_new`, `map_set`, `map_get`, `map_has`, `map_remove`, `map_keys`, `map_len`) and `StringBuilder` (`sb_new`, `sb_push`, `sb_to_string`) |
| `std::io` | `println`, `print`, `eprintln`, `read_line`, `read_all_stdin` |
| `std::fs` | `read_to_string`, `write_string`, `append_string`, `exists`, `is_dir`, `list_dir`, `mkdir_all`, `copy_file`, `remove_file` |
| `std::env` | `args`, `get`, `get_or`, `cwd`, `temp_dir`, `home_dir`, `os_name` |
| `std::time` | `now_unix_secs`, `now_unix_millis`, `monotonic_ms`, `elapsed_ms`, `sleep_ms` |
| `std::process` | `run`, `capture` (stdout + exit code), `exit` |
| `std::net` | TCP client/server (`tcp_connect`, `tcp_listen`, `tcp_accept`, `tcp_read`, `tcp_read_all`, `tcp_write`, `tcp_close`, `tcp_close_listener`) + pure-XCaml `http_get` |
| `std::sync` | Native OCaml 5.5 multicore `Domain` (`spawn`, `join`), `Atomic` (`atomic_new`, `atomic_get`, `atomic_set`, `atomic_fetch_add`), `Mutex` (`mutex_new`, `mutex_lock`, `mutex_unlock`, `mutex_with`) |
| `std::testing` | `assert_true`, `assert_eq`, `assert_ne`, `assert_ok`, `assert_err`, `fail` |

---

## Project Layout Conventions

XCaml follows Cargo's familiar convention-over-configuration layout:

```text
my-project/
├── xcaml.toml              # Package manifest ([package] name, version, edition)
├── xcaml-toolchain.toml    # Optional pinned toolchain (managed by xcamlup)
├── src/
│   ├── lib.xc              # Crate library root (`use crate::Item;`)
│   ├── main.xc             # Default binary (`xcaml run`)
│   ├── crypto/
│   │   └── hash.xc         # Nested module (`use crate::crypto::hash;`)
│   └── bin/
│       └── worker.xc       # Extra binary (`xcaml run --bin worker`)
├── examples/
│   └── demo.xc             # Runnable example (`xcaml run --example demo`)
└── tests/
    └── integration.xc      # Integration test suite (`xcaml test`)
```

---

## Documentation & Resources

- [**The XCaml Book**](book/src/SUMMARY.md) — 12-chapter comprehensive guide (mdBook-compatible in `book/` + interactive HTML reader in `website/book/index.html`)
- [**AGENTS.md**](AGENTS.md) — Persistent engineering guide for contributors and AI coding agents
- [**ROADMAP.md**](ROADMAP.md) — Milestone tracker and implementation status
- [**docs/LANGUAGE_SPEC.md**](docs/LANGUAGE_SPEC.md) — Formal syntax and semantics specification
- [**docs/ARCHITECTURE.md**](docs/ARCHITECTURE.md) — OCaml 5.5.2 compiler internals and XCaml subsystems
- [**docs/DIAGNOSTICS.md**](docs/DIAGNOSTICS.md) — Structured diagnostics, error codes, and constraint provenance
- [**docs/DESIGN.md**](docs/DESIGN.md) — Language philosophy and design rationale
- [**docs/UPSTREAM.md**](docs/UPSTREAM.md) — Upstream OCaml history, licensing, and sync strategy
- [**docs/rfcs/**](docs/rfcs/) — Numbered RFCs (`0001`–`0005`) covering arity packs, diagnostics, modules, effects/numerics, and the XCaml-written stdlib

---

## License

XCaml is forked from **OCaml 5.5.2** and preserves full upstream Git history and copyright notices.
The underlying OCaml Core System is distributed under the **GNU Lesser General Public License (LGPL) version 2.1 with the OCaml linking exception** (see [LICENSE](LICENSE)). All original XCaml additions follow the same license terms to ensure seamless linking and distribution.
