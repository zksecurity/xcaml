# 3. Common Programming Concepts

## Variables and Mutability

Bindings introduced with `let` are **immutable by default**:

```rust
let balance = 1000;
let label: String = "checking";
```

When you genuinely want local mutable state (such as a loop counter), opt in explicitly with `let mut`:

```rust
let mut sum = 0;
let mut i = 1;
while i <= 10 {
    sum = sum + i;
    i = i + 1;
}
```

If you declare `let mut x = 1;` and never reassign `x`, `xcaml lint` emits `L0004` and `xcaml fix` removes the redundant `mut` automatically.

## Built-In and Fixed-Width Types

XCaml uses PascalCase for all type names:

| Type | Description | Literal Examples |
|---|---|---|
| `Int` | Native tagged integer | `0`, `42`, `1_000_000`, `0xff`, `0b1010` |
| `Int64` | Signed 64-bit integer | `42i64`, `1_000_000_000_000i64` |
| `UInt64` | Unsigned 64-bit integer (zero-overhead unboxed) | `0u64`, `0xFFFF_FFFF_FFFF_FFFFu64` |
| `UInt32` | Unsigned 32-bit integer (zero-overhead unboxed) | `0u32`, `4_000_000_000u32` |
| `Float` | IEEE 754 64-bit float | `3.14`, `1.0e-5` |
| `Bool` | Boolean | `true`, `false` |
| `Char` | ASCII/byte character | `'a'`, `'\n'` |
| `String` | Immutable string | `"hello\nworld"` |
| `Unit` | Single unit value | `()` |

### Unified Arithmetic & Safe Conversions

Unlike OCaml, XCaml does **not** force you to write `+.`, `-.`, `*.`, `/.` or `Int64.add`. The operators `+`, `-`, `*`, `/`, `%`, unary `-`, and `<`, `<=`, `>`, `>=` work uniformly on `Int`, `Float`, `Int64`, `UInt64`, and `UInt32`:

```rust
fn kinetic_energy(mass: Float, v: Float) -> Float {
    0.5 * mass * v * v
}

let mask = 0xFFFFFFFFFFFFFFFFu64;
let half = mask / 2u64;     // true unsigned 64-bit division!
```

Mixing two different numeric types (like `1 + 2.5`) is always a compile-time error (`E0012`). Use `std::convert` for explicit, safe conversions (`int_to_uint64`, `int64_to_int`, etc. return `Option<T>` when narrowing or checking sign).

## Functions, Explicit Arity, and Closures

Functions require parentheses for both declarations and calls, and **never perform accidental partial application**:

```rust
fn add(x, y) {
    x + y
}

let total = add(1, 2);
let inc = (x) => add(x, 1);  // explicit closure for partial application
```

Calling `add(1)` is a static arity error (`E0013`) — even on polymorphic functions like `fn id(x) { x }` called as `id(1, 2)`.

Recursion and mutual recursion are detected automatically via Tarjan SCC analysis — no `let rec` keyword is ever needed:

```rust
fn is_even(n: Int) -> Bool {
    if n == 0 { true } else { is_odd(n - 1) }
}

fn is_odd(n: Int) -> Bool {
    if n == 0 { false } else { is_even(n - 1) }
}
```

## Expressions and Control Flow

Blocks `{ ... }`, `if / else`, and `match` are all expressions. The final expression without a trailing `;` is the block's return value. Use `|>` to chain single-argument transformations cleanly:

```rust
let result = 5 |> (x) => x * 2 |> (x) => x + 1;
```
