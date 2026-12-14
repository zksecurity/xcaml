# RFC 0004: Unified Numeric Operators, Fixed-Width Integers, Algebraic Effects, and Multicore Concurrency

- **Status:** Accepted (Implemented in v0.1)
- **Area:** Language Design / Standard Library / Lowering

## Problem

1. **Separate arithmetic operators (`+` vs `+.`) and missing unsigned integers:** OCaml requires separate floating-point operators (`+.`, `-.`, `*.`, `/.`), lacks native unsigned `UInt64`/`UInt32` types with unsigned division/comparison, and forces users to memorize `Int64.add` / `Int32.unsigned_div`.
2. **OCaml 5.5 parity:** XCaml inherits OCaml 5.5.2's multicore domain runtime and algebraic effect fiber stacks, so XCaml programs should be able to use them natively through clean surface syntax (`effect`, `perform`, `handle`, and `std::sync`).

## Proposed Solution

### 1. Fixed-Width Integers (`Int64`, `UInt64`, `UInt32`)
- Literal suffixes: `42i64`, `42u64`, `42u32` (decimal, hex `0x...`, binary `0b...`, underscores `_`).
- Runtime representation in `Xcaml_prelude`:
  - `Int64` → OCaml `int64`
  - `UInt64` → `type xc_uint64 = Xc_u64 of int64 [@@unboxed]` (zero overhead; unsigned division via `Int64.unsigned_div`, unsigned comparison via `Int64.unsigned_compare`)
  - `UInt32` → `type xc_uint32 = Xc_u32 of int32 [@@unboxed]` (zero overhead; unsigned division via `Int32.unsigned_div`, unsigned comparison via `Int32.unsigned_compare`)
- Safe fallible conversions in prelude & `std::convert` (`int_to_uint64 : fn(Int) -> Option<UInt64>`, `int64_to_int : fn(Int64) -> Option<Int>`, etc.).

### 2. Unified Arithmetic (`+`, `-`, `*`, `/`, `%`, unary `-`, `<`, `<=`, `>`, `>=`)
- `Xcaml_lower` performs deterministic local numeric type propagation from literals, parameter/return annotations, `let` bindings, and record field types.
- Selects the exact monomorphic primitive (`+`/`+.`/`Xc_int64.add`/`Xc_uint64.add`/`Xc_uint32.add`) with zero runtime dispatch overhead.
- Unconstrained operators default to `Int`, preserving full Hindley–Milner inference (`fn double(x) { x * 2 }` infers `fn(Int) -> Int`).
- Mixing distinct numeric types (e.g. `1 + 2.5`) remains a static type error (`E0012`) — no implicit widening.

### 3. Algebraic Effects (`effect`, `perform`, `handle`)
- Top-level `effect Name(T1, ...) -> R;` lowers directly to OCaml 5.5's `type _ Stdlib.Effect.t += Name : T1 * ... -> R Stdlib.Effect.t`.
- `perform(Name(...))` invokes `Stdlib.Effect.perform`.
- `handle expr { effect Pat, k => body, ... }` lowers directly to OCaml 5.5's native `Ppat_effect` handler (`match expr with | effect Pat, k -> body`), with `continue(k, v)` calling `Stdlib.Effect.Deep.continue`.

### 4. Multicore Concurrency (`std::sync`)
- Exposes OCaml 5.5's `Domain`, `Atomic`, and `Mutex` via `std::sync::{spawn, join, recommended_domain_count, atomic_new, atomic_get, atomic_set, atomic_fetch_add, mutex_new, mutex_protect}`.

## Open Questions

- Full ad-hoc numeric polymorphism (typeclasses / traits for generic numeric functions like `fn sum<T: Num>(xs: List<T>) -> T`) is deferred to a future RFC.
