# AGENTS.md — Engineering Guide for XCaml Contributors and Coding Agents

This document is the persistent reference for coding agents and engineers working on XCaml.

## Repository Layout

```text
/home/dev/xcaml/
├── Makefile                    # Builds OCaml backend (`make ocaml`), XCaml compiler, 62-module stdlib, CLI, tests
├── src/
│   ├── xcaml_ast.ml            # XCaml surface AST with exact Location.t spans
│   ├── xcaml_lexer.ml          # Hand-written UTF-8/ASCII lexer with precise spans & recovery
│   ├── xcaml_parser.ml         # Recursive-descent + Pratt parser with error recovery
│   ├── xcaml_provenance.ml     # Constraint provenance & definition-span index for diagnostics
│   ├── xcaml_diag.ml           # Structured diagnostics (codes, MultiSpan, notes, fixes, JSON, TTY)
│   ├── xcaml_type_print.ml     # Pretty-prints OCaml Types.type_expr in XCaml syntax
│   ├── xcaml_lower.ml          # Lowers Xcaml_ast -> OCaml 5.5.2 Parsetree + Tarjan SCC + std::* registry
│   ├── xcaml_module.ml         # Directory-based module discovery, xcaml.toml, dep graph, pub visibility
│   ├── xcaml_compiler.ml       # In-process driver calling OCaml Typemod + Optcompile + Asmlink
│   ├── xcaml_query.ml          # Semantic queries over Typedtree (type-of, symbols)
│   ├── xcaml_fmt.ml            # Canonical comment-preserving source formatter for .xc files
│   ├── xcaml_lint.ml           # Clippy-style lints (L0001-L0008) & auto-fix engine
│   ├── xcaml_cli.ml            # Unified `xcaml` CLI (new, build, run, check, test, fmt, lint, fix, explain, ...)
│   └── xcamlup_main.ml         # Rustup-style toolchain manager (`xcamlup`)
├── runtime/
│   └── xcaml_prelude.ml        # Tier-1 minimal runtime (__xc_0..__xc_12, Result, Option, Xc_rt OS primitives)
├── stdlib/                     # Tier-2 batteries-included Go + Rust stdlib written in pure XCaml (62 modules)
│   ├── core/                   # option.xc, result.xc, convert.xc, iter.xc
│   ├── collections/            # list.xc, vec.xc, hashmap.xc, hashset.xc, deque.xc, heap.xc, numarray.xc
│   ├── text/                   # string.xc, fmt.xc, regex.xc, template.xc, utf8.xc, html.xc, tabwriter.xc
│   ├── io/                     # io.xc, bufio.xc, fs.xc, path.xc, glob.xc
│   ├── os/                     # env.xc, process.xc, flag.xc, log.xc, time.xc
│   ├── sync/                   # sync.xc (Domain/Atomic/Mutex/WaitGroup/Once/RwLock), chan.xc, context.xc
│   ├── net/                    # tcp.xc, http.xc (Router/cookies/chunked), url.xc, netip.xc, mime.xc, websocket.xc
│   ├── encoding/               # bytes.xc, codec.xc, base32.xc, pem.xc, asn1.xc, json.xc, csv.xc, toml.xc, xml.xc, png.xc
│   ├── compress/               # compress.xc (DEFLATE, ZLIB, GZIP)
│   ├── archive/                # archive.xc (TAR, ZIP)
│   ├── crypto/                 # sha256.xc, sha512.xc, aes.xc, chacha.xc, x25519.xc, ed25519.xc, x509.xc, hash.xc
│   ├── math/                   # math.xc, bigint.xc, rand.xc, sort.xc
│   └── testing/                # testing.xc
├── tests/                      # Parser, typecheck, diagnostic snapshot, stdlib, e2e native, and CLI tests
├── book/                       # The XCaml Programming Language Book (mdBook-compatible Markdown chapters)
├── website/                    # Landing page (index.html) & generated web book reader (book/index.html)
├── scripts/                    # Installer (install.sh) & web book generator (build_book_html.py)
├── docs/                       # Architecture, design, language spec, diagnostics, upstream, RFCs
├── examples/                   # End-to-end runnable XCaml example projects
├── ocaml/                      # Forked upstream OCaml 5.5.2 compiler backend (full git history preserved)
├── README.md
├── AGENTS.md
└── ROADMAP.md
```

## Build & Test Commands

### 1. Build Upstream OCaml 5.5.2 Backend (once, or after editing `ocaml/typing/` / `ocaml/asmcomp/`)

```bash
make ocaml
```

### 2. Build XCaml Toolchain (`xcaml`, `xcamlc`, `xcamlup`, prelude & 62-module `stdlib`)

```bash
make
```

This builds native binaries linked directly against the fork's `compilerlibs/ocamlcommon.cmxa` and `compilerlibs/ocamloptcomp.cmxa`, compiles all 62 `stdlib/<category>/*.xc` modules into `xcaml_std.cmxa`, and installs them into `_install/bin/` and `_install/lib/xcaml/`.

### 3. Run XCaml Test Suite

```bash
make test
```

Runs:
- Lexer & parser unit tests (including syntax error recovery)
- Positive & negative type-checking tests (including arity mismatch, type mismatch, private visibility, exhaustiveness)
- Diagnostic snapshot tests (both human-readable multi-span rendering and JSON schema)
- End-to-end native compilation, OCaml fork feature (#1-#6), & stdlib vector tests (59 tests)
- Unified CLI integration tests (`new`, `build`, `run`, `check`, `test`, `fmt`, `lint`, `fix`, `explain`, `type-of`, `symbols`, `xcamlup`)

### 4. Run Upstream OCaml Regression Tests

```bash
make test-ocaml
```

## Key Architectural Invariants

1. **In-process OCaml Compiler Integration (Never String-Transpiling):**
   - `xcaml` links directly against `compilerlibs/ocamlcommon.cmxa` and `compilerlibs/ocamloptcomp.cmxa`.
   - `Xcaml_lower` produces a valid OCaml 5.5.2 `Parsetree.structure` preserving exact `.xc` `Location.t` spans.
   - `Xcaml_compiler` invokes `Typemod.type_implementation`, `Optcompile` / `Asmgen`, and `Asmlink` directly in-process.
   - Diagnostics inspect typed OCaml exceptions (`Typecore.Error`, `Env.Error`, `Typetexp.Error`, `Typedecl.Error`, `Typemod.Error`) and `Errortrace.unification_error` — **never** regex-rewriting formatted OCaml error strings.

2. **Explicit Multi-Argument Functions & Zero Accidental Partial Application (RFC 0001):**
   - Every XCaml function of arity `k` uses nominal argument pack types from `Xcaml_prelude`:
     - `k = 0`: `__xc_0 -> 'r`
     - `k = 1`: `'a __xc_1 -> 'r` (`[@@unboxed]`, zero runtime overhead)
     - `k = 2..12`: `('a1, ..., 'ak) __xc_k -> 'r`
   - Because `__xc_0`, `__xc_1`, `__xc_2`, ... are distinct nominal type constructors, arity mismatches are caught statically even on polymorphic functions (`id(1, 2)` fails cleanly!) and never collide with tuples (`add(pair)` fails cleanly!).
   - `Xcaml_type_print` always formats `'a __xc_1 -> 'r` as `fn(a) -> r` and `('a, 'b) __xc_2 -> 'r` as `fn(a, b) -> r`.

3. **Identifier & Type Naming Convention:**
   - XCaml user type names are PascalCase (`Account`, `TransferError`) and lower to `xc_t_<Name>` in OCaml `Parsetree` so they never collide with OCaml lowercase keywords or built-ins.
   - Built-in XCaml types map cleanly: `Int -> int`, `Float -> float`, `String -> string`, `Bool -> bool`, `Char -> char`, `Unit -> unit`, `Bytes -> bytes`, `Int64 -> int64`, `Int32 -> int32`, `List<T> -> 'a list`, `Array<T> -> 'a array`, `Option<T> -> 'a option`, `Result<T, E> -> ('a, 'e) Xcaml_prelude.xc_result`.
   - `Xcaml_type_print` reverses this mapping in every diagnostic and `type-of` query.

4. **OCaml 5.5.2 Parsetree Notes:**
   - Functions use `Pexp_function (params, constraint_opt, Pfunction_body body)` (not legacy `Pexp_fun`).
   - Tuples use labeled elements `(None, x)` in `Ptyp_tuple`, `Ppat_tuple (_, Closed)`, and `Pexp_tuple`.
   - `Location.input_lexbuf` and source file cache must be populated so source snippets render accurately.

5. **Preserve Upstream Compatibility:**
   - Upstream OCaml `.ml`/`.mli` compilation and `testsuite/` tests must keep passing.
   - Keep XCaml code isolated in `xcaml/` unless a compiler-internal extension (like provenance hooks in `typing/`) is genuinely required, and document any upstream file modifications in `docs/UPSTREAM.md`.

6. **Engineering Standards:**
   - Record significant design decisions in `docs/rfcs/NNNN-*.md`.
   - Every new diagnostic code must have an entry in `Xcaml_diag.explain_code` and a snapshot test.
   - Never fake or hardcode outputs; verify every feature by building and running tests.
