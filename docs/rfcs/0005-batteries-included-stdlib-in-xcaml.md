# RFC 0005: Batteries-Included Standard Library Written in XCaml

- **Status:** Accepted (Implemented in v0.1)
- **Area:** Standard Library / Architecture

## Problem

OCaml's traditional `Stdlib` is intentionally minimal, forcing users to install third-party libraries (`yojson`, `base64`, `fpath`, `bos`, `lwt`/`eio`, `alcotest`) for everyday tasks like JSON parsing, hex/base64 encoding, path manipulation, filesystem traversal, and subprocess execution. Furthermore, implementing XCaml's standard library in OCaml misses the opportunity to dogfood XCaml itself and exposes inconsistent argument orders and exception-heavy APIs.

## Proposed Solution

Adopt a two-tier, Go-inspired "batteries-included" standard library architecture:

1. **Tier 1 — Minimal Runtime Primitives (`xcaml/runtime/xcaml_prelude.ml`):**
   - Compiler-level argument packs (`__xc_0`..`__xc_12`), core types (`Option`, `Result`, `UInt32`, `UInt64`), and prelude helpers.
   - An internal `Xc_rt` module providing thin OS/runtime bindings (backed by OCaml's `Stdlib`, `Unix`, `Domain`, `Atomic`, `Mutex`, `Effect`) for syscalls and low-level primitives.
2. **Tier 2 — Standard Library Written in XCaml (`xcaml/stdlib/*.xc`):**
   - 18 cohesive modules written in `.xc` itself, compiled by `xcamlc --stdlib-module` into `xc_std__<mod>.{cmi,cmx,o}` and archived into `xcaml_std.cmxa`:
     - Core data & combinators: `std::option`, `std::result`, `std::list`, `std::string`, `std::math`, `std::convert`, `std::collections`
     - Go-style batteries: `std::path`, `std::json` (recursive-descent parser & serializer), `std::encoding` (hex & base64), `std::fs`, `std::env`, `std::time`, `std::process`, `std::net` (TCP sockets & HTTP/1.1 GET), `std::io`
     - Concurrency & testing: `std::sync` (OCaml 5.5 `Domain`, `Atomic`, `Mutex`), `std::testing`
   - Consistent argument order (receiver/collection first), explicit fallibility via `Option<T>` and `Result<T, String>`, zero surprise `Not_found` exceptions.
   - Automatically linked into every XCaml binary alongside `unix.cmxa` and `xcaml_prelude.cmx`.

## Open Questions

- Adding TLS/HTTPS (`std::http`), regular expressions (`std::regex`), cryptographic hashes (`std::crypto::sha256`), and UTF-8 grapheme iteration are natural next additions in pure `.xc`.
