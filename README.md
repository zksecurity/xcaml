# XCaml

**ML type inference. Rust ergonomics. Go-style batteries included. Native speed.**

**XCaml** is an independent, statically typed, garbage-collected functional programming language built on a direct fork of the **OCaml 5.5.2** compiler. It compiles `.xc` source files **in-process** through OCaml's type checker, optimizer, native x86-64/ARM64 code generator, and multicore runtime — never string-transpiling and never requiring a borrow checker.

- **OCaml 5.5.2 at the core** — Hindley–Milner type inference, algebraic data types, exhaustive pattern matching, native algebraic effect handlers, multicore `Domain`s, and a battle-tested GC.
- **Direct OCaml 5.5.2 compiler fork enhancements** ([RFC 0006](docs/rfcs/0006-ocaml-compiler-fork-extensions.md)) — multi-error typecheck recovery in `Typemod`, true type-directed dot-method calls (`x.trim().to_upper()`, `[1,2,3].map(...).sum()`) and annotation-free unified arithmetic in `Typecore`, deep multi-hop constraint provenance in `Types.link_type`, zero-allocation uncurried multi-arg pack elimination in `Simplif`, compiler-derived structural `show(x)`/`println(x)`/`dbg(x)` + compile-time rejection of function equality (`E0025`), and unboxed contiguous `U32Array`/`U64Array`/`I64Array`/`F64Array`.
- **Rust-grade ergonomics** — parenthesized calls with strict arity (zero accidental partial application), private-by-default directory modules, Cargo project conventions (`src/lib.xc`, `src/main.xc`, `src/bin/`, `examples/`, `tests/`), `xcamlup` toolchain manager, built-in `xcaml fmt` / `xcaml lint` / `xcaml fix`, and multi-span provenance diagnostics.
- **Go & Rust–inspired batteries-included standard library — written in XCaml itself** — **62 hierarchically organized `std::*` modules** in [`stdlib/`](stdlib/) (`std::crypto::{aes, chacha, sha256, sha512, x25519, ed25519, x509}`, `std::encoding::{json, csv, toml, xml, base32, pem, asn1, png}`, `std::collections::{vec, hashset, deque, heap, numarray}`, `std::net::{http, websocket, netip, mime, url, tcp}`, `std::math::bigint`, `std::io::{bufio, glob}`, `std::sync::{sync, chan, context}`, ...) compiled with `xcamlc` into native code.
- **First-class AI coding agent UX** — deterministic `--json` diagnostics, machine-applicable `xcaml fix`, and semantic Typedtree queries (`xcaml type-of`, `xcaml symbols`, `xcaml explain`).

> **Website:** [zksecurity.github.io/xcaml](https://zksecurity.github.io/xcaml/) ([source](website/index.html))  
> **Read the Book:** [**The XCaml Programming Language**](https://zksecurity.github.io/xcaml/book/) (12 chapters in [`book/`](book/), auto-deployed to GitHub Pages)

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
# 1. Build the forked OCaml 5.5.2 backend (in ocaml/) once into _install/
make ocaml

# 2. Build xcamlc, xcaml, xcamlup, runtime prelude, and all 62 hierarchical stdlib modules
make

# 3. Link your local build into xcamlup (optional)
./_install/bin/xcamlup toolchain link local-dev ./_install

# 4. Run the full XCaml test suite (59 tests)
make test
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

## Batteries-Included Standard Library (62 Modules in Pure XCaml)

XCaml uses a **two-tier standard library architecture** (see [RFC 0005](docs/rfcs/0005-batteries-included-stdlib-in-xcaml.md)):
1. **Tier 1 ([`runtime/xcaml_prelude.ml`](runtime/xcaml_prelude.ml))** — Minimal compiler runtime (arity packs `__xc_0..12`, core `Option`/`Result`/fixed-width integer representations, unboxed `Bigarray` numeric array primitives, and thin OS/Unix/Domain/Condition primitives in `rt::*`).
2. **Tier 2 ([`stdlib/`](stdlib/))** — **62 pure-XCaml modules organized hierarchically** across 13 Go & Rust–inspired namespaces (both nested paths like `use std::crypto::ed25519;` and short aliases like `use std::json;` resolve to the same native compilation unit):

| Namespace | Modules (`stdlib/<cat>/*.xc`) | What's Included |
| --- | --- | --- |
| **`std::core::*`** | `option`, `result`, `convert`, `iter` | Rust-grade `Option`/`Result` combinators (`unwrap_or_else`, `map_or`, `zip`, `flatten`, `transpose`), checked numeric conversions, and `iter` pipelines (`chunk`, `windows`, `partition`, `group_by`, `scan`, `filter_map`, `min_by`/`max_by`) |
| **`std::collections::*`** | `list`, `vec`, `hashmap`, `hashset`, `deque`, `heap`, `numarray` | Immutable `List<T>`, resizable `Vec<T>`, `HashMap<K,V>`, `HashSet<T>`, O(1) ring-buffer `Deque<T>`, binary `Heap<T>`, and contiguous unboxed `U32Array`/`U64Array`/`I64Array`/`F64Array` |
| **`std::crypto::*`** | `sha256`, `sha512`, `aes`, `chacha`, `x25519`, `ed25519`, `x509`, `hash` | Pure-XCaml FIPS 180-4 SHA-256/SHA-384/SHA-512 & HMAC, FIPS 197 AES-128/192/256 + CTR + AES-GCM, RFC 8439 ChaCha20-Poly1305 AEAD, HKDF, PBKDF2, RFC 7748 X25519, RFC 8032 Ed25519, X.509 v3 DER/PEM certs, `uuid_v4`, CRC-32, FNV-1a, Adler-32 |
| **`std::encoding::*`** | `json`, `csv`, `toml`, `xml`, `codec`, `base32`, `pem`, `asn1`, `bytes`, `png` | Pure-XCaml JSON, RFC 4180 CSV, TOML, XML, Hex, RFC 4648 Base64 & Base32, RFC 7468 PEM, ASN.1 DER, binary endian codecs, and RGBA PNG encoder/decoder |
| **`std::compress` / `archive`** | `compress`, `archive` | Pure-XCaml RFC 1951 DEFLATE (LZ77 + fixed/dynamic Huffman), ZLIB, GZIP, POSIX ustar TAR, and DEFLATE ZIP |
| **`std::net::*`** | `tcp`, `http`, `url`, `netip`, `mime`, `websocket` | Raw TCP sockets, HTTP/1.1 client & server (`Router` with `:param`, cookies, chunked transfer, `serve`), RFC 3986 URLs, IPv4/IPv6 + CIDR (`netip`), MIME & multipart form-data, and RFC 6455 WebSocket framing + handshake |
| **`std::text::*`** | `string`, `fmt`, `regex`, `template`, `utf8`, `html`, `tabwriter` | String utilities, `fmt::sprintf`, pure-XCaml regex engine, Go-style `text/template` + auto-escaping `html/template`, strict RFC 3629 UTF-8, HTML entity codecs, and elastic `tabwriter` |
| **`std::io::*`** | `io`, `bufio`, `fs`, `path`, `glob` | Console I/O, `BufReader`/`BufWriter`/`scan_lines`/`scan_words`, typed `Result` filesystem ops, POSIX path normalization, and globstar `**` matching & directory walking |
| **`std::os::*`** | `env`, `process`, `flag`, `log`, `time` | Env vars, subprocess stdout capture, Go-style CLI flags, structured key-value logging, monotonic clocks, `Duration` helpers, and UTC RFC 3339 `DateTime` |
| **`std::sync::*`** | `sync`, `chan`, `context` | Native OCaml 5.5 multicore `Domain`, `Atomic`, `Mutex`, `WaitGroup`, `Once`, `RwLock<T>`, Go-style buffered & unbuffered rendezvous channels (`chan`), and cancellable/timeout `Context` |
| **`std::math::*` / `testing`** | `math`, `bigint`, `rand`, `sort`, `testing` | Integer/float math, arbitrary-precision `BigInt` (`mod_pow`, `mod_inv`, `gcd`, Miller–Rabin primality), SplitMix64 + XorShift64\* PRNG, sorting & binary search, and test assertions |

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
