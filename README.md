# XCaml

**ML type inference. Rust ergonomics. Go-style batteries included. Native speed.**

**XCaml** is an independent, statically typed, garbage-collected functional programming language built on a direct fork of the **OCaml 5.5.2** compiler. It compiles `.xc` source files **in-process** through OCaml's type checker, optimizer, native x86-64/ARM64 code generator, and multicore runtime — never string-transpiling and never requiring a borrow checker.

- **OCaml 5.5.2 at the core** — Hindley–Milner type inference, algebraic data types, exhaustive pattern matching, native algebraic effect handlers, multicore `Domain`s, and a battle-tested GC.
- **Rust-grade ergonomics** — parenthesized calls with strict arity (zero accidental partial application), private-by-default directory modules, Cargo project conventions (`src/lib.xc`, `src/main.xc`, `src/bin/`, `examples/`, `tests/`), `xcamlup` toolchain manager, built-in `xcaml fmt` / `xcaml lint` / `xcaml fix`, and multi-span provenance diagnostics.
- **Go-style batteries-included standard library — written in XCaml itself** — **39 `std::*` modules** in [`xcaml/stdlib/`](xcaml/stdlib/) compiled with `xcamlc` into native code: FIPS 197 AES-GCM, RFC 8439 ChaCha20-Poly1305, SHA-256/HMAC/HKDF/PBKDF2, RFC 1951 DEFLATE/GZIP/ZLIB, TAR & ZIP archives, HTTP/1.1 client & server, URLs, JSON, CSV, regex, UTF-8/HTML/templates, Go-style multicore channels & contexts, CLI flags, `fmt::sprintf`, structured logging, PRNG, binary search/sort, filesystem, processes, and TCP sockets.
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
2. **Tier 2 (`xcaml/stdlib/*.xc`)** — **39 cohesive `std::*` modules written directly in XCaml** (translated from Go's standard library) and compiled by `xcamlc` into `xcaml_std.cmxa`:

| Module | Go Equivalent | What's Included |
| --- | --- | --- |
| `std::crypto` | `crypto/sha256`, `hmac`, `subtle`, `rand` | Pure-XCaml FIPS 180-4 `sha256_bytes`/`sha256_hex`, RFC 2104 `hmac_sha256_bytes`/`hmac_sha256_hex`, `constant_time_eq`, `random_bytes`/`random_hex`, `uuid_v4` |
| `std::aes` | `crypto/aes`, `crypto/cipher` | Pure-XCaml FIPS 197 AES-128/192/256, AES-CTR (`ctr_xor`), NIST SP 800-38D AES-GCM AEAD (`gcm_seal`/`gcm_open`) |
| `std::chacha` | `chacha20poly1305`, `hkdf`, `pbkdf2` | Pure-XCaml RFC 8439 ChaCha20, Poly1305, ChaCha20-Poly1305 AEAD (`aead_seal`/`aead_open`), RFC 5869 `hkdf_sha256`, RFC 2898 `pbkdf2_hmac_sha256` |
| `std::compress` | `compress/flate`, `gzip`, `zlib` | Pure-XCaml RFC 1951 DEFLATE (LZ77 + fixed/dynamic Huffman), RFC 1950 ZLIB, RFC 1952 GZIP |
| `std::archive` | `archive/tar`, `archive/zip` | Pure-XCaml POSIX ustar TAR (`tar_create`/`tar_extract`) and DEFLATE ZIP (`zip_create`/`zip_extract`) |
| `std::hash` | `hash/fnv`, `crc32`, `adler32` | Pure-XCaml `fnv1a_32`, `fnv1a_64`, IEEE `crc32_ieee`, RFC 1950 `adler32` |
| `std::bytes` | `bytes` / `encoding/binary` | Byte sequences, `xor`, `index_byte`, big/little-endian codecs (`put_u16/u32/u64_be/le`, `get_u16/u32/u64_be/le`) |
| `std::url` | `net/url` | RFC 3986 `parse`, `to_string`, `effective_port`, `query_escape`/`query_unescape`, `parse_query`/`encode_query` |
| `std::http` | `net/http` | Pure-XCaml HTTP/1.1 client & server (`get`, `post`, `request`, `serve_once`, `parse_request`, `parse_response`, `format_response`, `json_response`, `header_get`) |
| `std::utf8` | `unicode/utf8` | Strict RFC 3629 `valid`, `decode_rune`, `encode_rune`, `rune_count`, `runes`, `from_runes` |
| `std::html` | `html` | `escape_string`, `unescape_string` (named + decimal/hex numeric entities) |
| `std::template` | `text/template`, `html/template` | `render` & auto-escaping `render_html` (`{{ .path }}`, `if`/`else`, `range`, `raw`, comments) |
| `std::json` | `encoding/json` | Pure-XCaml recursive-descent `parse`, `stringify`, `Json` ADT, `get`, `as_string`, `as_number`, `as_bool`, `as_array` |
| `std::csv` | `encoding/csv` | Pure-XCaml RFC 4180 `parse`, `parse_with_delimiter`, `stringify`, `stringify_row` |
| `std::encoding` | `encoding/hex`, `base64` | Pure-XCaml `hex_encode`/`hex_decode`, RFC 4648 `base64_encode`/`base64_decode` |
| `std::regex` | `regexp` | Pure-XCaml regex engine (`compile`, `is_match`, `find`, `find_all`, `replace_all`, `split`) |
| `std::chan` | Go `chan T` | Multicore buffered & unbuffered synchronous rendezvous channels (`make`, `send`, `try_send`, `recv`, `try_recv`, `close`, `drain`) |
| `std::context` | `context` | Cancellation, deadlines/timeouts, and request-scoped values (`background`, `with_cancel`, `with_timeout_ms`, `with_value`, `cancel`, `err`, `is_done`, `value`) |
| `std::flag` | `flag` | CLI argument parser (`parse`, `get_string`, `get_int`, `get_bool`, `has`, `args`) |
| `std::fmt` | `fmt` | `sprintf` (`%s`, `%d`, `%f`, `%b`, `%x`, `%X`, `%q`, `%%`), `printf`, `println_fmt`, `quote` |
| `std::log` | `log` / `log/slog` | Structured logger (`new_logger`, `set_level`, `debug`/`info`/`warn`/`error`, `log_fields`) |
| `std::rand` | `math/rand/v2` | SplitMix64 + XorShift64\* PRNG (`new_rng`, `from_time`, `next_u64`, `int_range`, `next_float`, `shuffle`, `choose`) |
| `std::sort` | `sort` / `slices` | `sort_ints`, `sort_floats`, `sort_strings`, `sort_by`, `is_sorted_ints`, `binary_search_int`, `binary_search_by`, `compact` |
| `std::list` | `slices` | `length`, `head`, `tail`, `rev`, `append`, `concat`, `map`, `filter`, `flat_map`, `fold`, `any`, `all`, `find`, `sum`, `range`, `take`, `drop`, `zip`, `enumerate`, `sort`, `dedup` |
| `std::string` | `strings` / `strconv` | `length`, `trim`, `split`, `join`, `contains`, `starts_with`, `ends_with`, `index_of`, `replace`, `slice`, `repeat`, `pad_left`, `pad_right`, `to_upper`, `to_lower`, `lines`, `to_int`, `to_float` |
| `std::math` | `math` | `abs`, `min`, `max`, `clamp`, `pow`, `gcd`, `lcm`, `sqrt`, `floor`, `ceil`, `sin`, `cos`, `log`, `exp`, `pi`, `e` |
| `std::convert` | `strconv` | Checked & infallible conversions across `Int`, `Int64`, `UInt64`, `UInt32`, `Float`, `String` |
| `std::path` | `path/filepath` | `join`, `basename`, `dirname`, `extension`, `is_absolute`, `normalize` |
| `std::collections` | `maps` | Mutable `HashMap` (`new_map`, `insert`, `get`, `contains`, `remove`, `keys`, `entries`, `length`) |
| `std::io` | `io` | `println`, `print`, `eprintln`, `read_line` |
| `std::fs` | `os` | `read_to_string`, `write_string`, `append_string`, `exists`, `is_dir`, `list_dir`, `mkdir_all`, `copy_file`, `remove_file` |
| `std::env` | `os` | `args`, `get`, `get_or`, `cwd`, `temp_dir`, `home_dir`, `os_name` |
| `std::time` | `time` | `now_unix_secs`, `now_unix_millis`, `monotonic_ms`, `elapsed_ms`, `sleep_ms` |
| `std::process` | `os/exec` | `run`, `capture` (stdout + exit code), `exit` |
| `std::net` | `net` | TCP client/server (`tcp_connect`, `tcp_listen`, `tcp_accept`, `tcp_read`, `tcp_read_all`, `tcp_write`, `tcp_close`) + `http_get` |
| `std::sync` | `sync` | Native OCaml 5.5 multicore `Domain` (`spawn`, `join`), `Atomic`, `Mutex` |
| `std::option` / `std::result` / `std::testing` | `errors` / `testing` | Combinators for `Option`/`Result` and test assertions |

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
