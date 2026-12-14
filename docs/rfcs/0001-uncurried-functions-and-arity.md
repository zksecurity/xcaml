# RFC 0001: Explicit Parenthesized Functions, Arity Checking, and Uncurried Representation

- **Status:** Accepted (Implemented in v0.1)
- **Area:** Language Design / Type System / Lowering

## Problem

OCaml's default curried function syntax (`f x y`) creates three major ergonomic problems for both humans and AI coding agents:

1. **Accidental partial application:** Calling `withdraw account` instead of `withdraw account 100` silently produces a function value of type `int -> ...` instead of an arity error, often manifesting as a confusing type mismatch far away from the mistake.
2. **Whitespace-application precedence bugs:** `f g x` vs `f (g x)` and `f -1` vs `f (-1)` are frequent sources of syntax and type confusion.
3. **Ambiguous arity in curried types:** In OCaml, `fn add(x, y) { x + y }` and `fn make_adder(x) { (y) => x + y }` both have OCaml type `int -> int -> int`, making it impossible for Hindley–Milner alone to reject `add(1)` or `make_adder(1, 2)` without a distinct multi-argument function representation.

## Proposed Solution

1. **Surface syntax:**
   - Function declarations require parenthesized, comma-separated parameter lists: `fn add(x, y) { x + y }`, `fn greet() { ... }`.
   - Function calls require parenthesized, comma-separated argument lists: `add(1, 2)`, `greet()`.
   - Closures use explicit arrow syntax: `(x) => add(x, 1)`, `() => 42`, `(x, y) => x + y`.
   - Partial application is explicit via closures rather than implicit currying.
2. **Type-level representation via nominal argument packs (`Xcaml_prelude`):**
   - Arity 0: `type __xc_0 = __Xc0` (immediate integer, zero allocation)
   - Arity 1: `type 'a __xc_1 = __Xc1 of 'a [@@unboxed]` (zero runtime overhead!)
   - Arity `k` (`2 <= k <= 12`): `type ('a1, ..., 'ak) __xc_k = __XcK of 'a1 * ... * 'ak` (flat inline constructor block)
   - Every XCaml function of arity `k` lowers to a function accepting `__xc_k`.
   - Every call `f(e1, ..., ek)` lowers to `f (__XcK (e1, ..., ek))` (or `f __Xc0` / `f (__Xc1 e1)`).
3. **Diagnostic integration:**
   - `Xcaml_type_print` renders `('a, 'b) __xc_2 -> 'r` as `fn(a, b) -> r`.
   - When unification fails between `__xc_m` and `__xc_n`, `Xcaml_diag` emits `E0013` (`wrong number of arguments: expected m, found n`).

## Alternative Designs

1. **Plain OCaml tuples (`'a * 'b -> 'c`):** Fails to distinguish `add(x, y)` from `take_pair(p)` where `p : (Int, Int)`, and fails to reject `id(1, 2)` on polymorphic `fn id(x) { x }`.
2. **Curried OCaml arrows + attribute checking:** Cannot distinguish `fn(Int, Int) -> Int` from `fn(Int) -> fn(Int) -> Int` across first-class higher-order functions.
3. **Modifying `Types.type_desc` directly (`Tarrow_uncurried`):** Highest performance long-term, but invasive across all of OCaml's `typing/` and `lambda/` during bootstrap.

## Implementation & Future Optimization Implications

- Requires zero changes to OCaml's `Ctype.unify`, `Parmatch`, or `Asmgen`.
- Zero heap overhead for 0-arg and 1-arg functions (`__xc_0` is immediate; `__xc_1` is `[@@unboxed]`).
- Future optimization in `lambda/translcore.ml` can recognize direct calls to `__xc_k` functions and pass arguments in CPU registers without changing any XCaml source or type semantics.

## Open Questions

- Arity > 12 can be supported by chaining `__xc_12` or generating packs dynamically if needed.
- Dedicated shorthand syntax for partial application (e.g. `add(_, 1)`) may be considered in a later RFC; `(x) => add(x, 1)` is clear and canonical today.
