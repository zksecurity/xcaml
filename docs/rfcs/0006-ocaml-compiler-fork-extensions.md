# RFC 0006: Direct OCaml 5.5.2 Compiler Fork Extensions

- **Status:** Implemented
- **Date:** 2026-12-14

## Problem

While XCaml's initial bootstrap achieved clean syntax, strict arity, hierarchical modules, and structured diagnostics purely in `src/` without patching upstream OCaml files, six high-leverage developer-experience and performance capabilities cannot be implemented cleanly in a frontend lowering pass alone:

1. **Multi-error typecheck recovery:** OCaml's `Typemod.type_structure` aborts on the first `Typecore.Error`, forcing developers and AI agents into one-error-per-compile loops.
2. **True type-directed method calls & arithmetic:** `x.method(args)` and unified `+`/`-`/`*`/`/`/`<`/`>` across `Int`/`Float`/`Int64`/`UInt64`/`UInt32` need the inferred type from OCaml's unifier, not syntactic local heuristics.
3. **Deep multi-hop constraint provenance:** Explaining *why* a type variable became `Int` three helper functions away requires recording binding locations inside OCaml's `Types.link_type`.
4. **Zero-allocation uncurried multi-arg calls:** Nominal arity packs (`Xc_pack2..12`) guarantee zero accidental partial application at the type level, but allocate a minor-heap block per call unless eliminated in the Lambda IR optimizer.
5. **Compiler-derived structural `show`/`println`/`dbg` & compile-time function equality rejection:** Printing arbitrary user records, ADTs, lists, tuples, `Option`, and `Result` without writing boilerplate printers—and catching `f == g` at compile time instead of crashing at runtime with `Invalid_argument "compare: functional value"`—requires access to `Env.find_type` and `Types.type_expr` during typechecking.
6. **Contiguous unboxed fixed-width numeric arrays:** Crypto, compression, and image code working on `UInt32`/`UInt64`/`Int64`/`Float` buffers benefits from flat unboxed `Bigarray.Array1` storage with zero element boxing and zero GC scanning.

## Proposed Solution

Apply four minimal, strictly opt-in patches to the forked OCaml 5.5.2 backend (`ocaml/`), gated by runtime flags or `[@xcaml.*]` Parsetree attributes so that upstream OCaml `.ml`/`.mli` compilation and `ocaml/testsuite/` remain 100% unchanged:

### 1. Multi-Error Typecheck Recovery (`ocaml/typing/typemod.{mli,ml}`)
- Added `Typemod.xc_recover_errors : bool ref`, `xc_reset_errors`, and `xc_get_errors`.
- When enabled during `type_structure`, an error in a top-level `Pstr_value` is recorded and the failing binding's identifiers are poisoned into `env` with fresh unconstrained type variables (`newvar ()`), allowing subsequent independent top-level items to continue typechecking and report all independent errors in one pass.

### 2. True Type-Directed Method Calls & Unified Arithmetic (`ocaml/typing/typecore.{mli,ml}`)
- `Xcaml_lower` marks `recv.method(args)` with `[@xcaml.method "method"]`, binary arithmetic/comparisons with `[@xcaml.binop "<op>"]`, and unary negation with `[@xcaml.unop "-"]`.
- Inside `Typecore.type_expect_`, `[@xcaml.method]` probes `recv` under `Btype.snapshot ()` (performing resolution *before* `Btype.backtrack snap` so polymorphic `Tlink`s stay intact). If `recv` is a record with a *function-typed* field of that name, it calls the closure field; otherwise it resolves `method` in the receiver type's defining module (`Xc_std__text__string`, `Xc_std__collections__list`, `Xc_std__core__option`, `Xc_std__core__result`, user type's module `M.method`, or local scope) and rewrites to `M.method(recv, args...)`. Missing methods raise `Xcaml_error ("E0026", ...)`.
- `[@xcaml.binop]` and `[@xcaml.unop]` inspect the inferred operand/expected types and dispatch directly to `Int`, `Float`, `Int64`, `UInt64`, or `UInt32` primitives—eliminating redundant local `: UInt32`/`: UInt64`/`: Float` annotations.
- `type_approx` skips `[@xcaml.*]`-annotated expressions so recursive function pre-approximation does not misinterpret the attribute carrier tuple.

### 3. Deep Unifier Constraint Provenance (`ocaml/typing/types.{mli,ml}` + `typecore.ml`)
- Added `Types.xc_provenance_enabled : bool ref`, `xc_current_loc : Location.t ref`, `xc_reset_provenance`, and `xc_lookup_provenance`.
- When enabled, `Types.link_type` records the first non-ghost source `Location.t` where each type variable ID is unified with a concrete type. `Xcaml_diag` queries this table as a fallback when surface AST provenance has no local hit, providing multi-hop secondary spans across helper functions.

### 4. Zero-Allocation Uncurried Multi-Arg Pack Elimination (`ocaml/lambda/simplif.ml`)
- Added `xc_eliminate_packs` inside `Simplif.simplify_lambda`:
  - **Pack beta-elimination:** Eliminates `Xc_pack2..12` allocation + immediate projection (`Pfield`) when a pack is constructed and consumed inline.
  - **Worker/wrapper uncurrying:** Rewrites internal non-recursive and recursive multi-arg functions taking an `Xc_packk` into direct `k`-argument uncurried workers while keeping a thin wrapper matching the module ABI for first-class/cross-module calls.

### 5. Structural `show(x)` / `println(x)` / `dbg(x)` & `E0025` Function Equality Rejection (`ocaml/typing/typecore.{mli,ml}`)
- `[@xcaml.show]`, `[@xcaml.println]`, and `[@xcaml.dbg]` inspect the inferred `Types.type_expr` inside the snapshot and synthesize an exact OCaml printer expression covering primitives, `List`, `Option`, `Result`, tuples, user records (`{ field: val, ... }`), and user ADTs (`Ctor(a, b)`). `dbg(x)` prints `[file:line] = <value>` to stderr and evaluates to `x`.
- `[@xcaml.eq]` and `[@xcaml.neq]` typecheck equality normally and then traverse the inferred operand types via `xc_type_contains_arrow`; if either contains a `Tarrow`, compilation fails with `E0025` instead of deferring to a runtime exception.

### 6. Unboxed Contiguous Numeric Arrays (`runtime/xcaml_prelude.ml` + `stdlib/collections/numarray.xc`)
- Exposed `U32Array`, `U64Array`, `I64Array`, and `F64Array` backed by OCaml's native unboxed `Bigarray.Array1` (`int32_elt`, `int64_elt`, `float64_elt`) in `Xc_rt`, wrapped with Rust-inspired bounds-checked (`Option`/`Result`) and `_unchecked` APIs in `std::collections::numarray`.
- Dogfooded immediately in `std::crypto::sha256`, `std::crypto::sha512`, `std::crypto::chacha`, and `std::net::websocket` (SHA-1).

## Compatibility Implications

- All hooks in `ocaml/` are disabled by default (`false`) and attribute-gated (`[@xcaml.*]`), preserving 100% upstream OCaml `.ml`/`.mli` compatibility (verified with `make test-ocaml`).
- New diagnostic codes `E0025` (function equality) and `E0026` (unknown method) are registered in `Xcaml_diag.explain_code` and tested in `tests/run_tests.py`.
