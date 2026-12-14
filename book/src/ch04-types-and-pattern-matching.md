# 4. Types, Records, ADTs, and Pattern Matching

## Records

Define named record types with `type`:

```rust
pub type User = {
    name: String,
    age: Int,
};
```

Construct records with `{ field: value }` (or shorthand `{ name, age }`), read fields with `.`, and produce updated copies with spread syntax `{ ...base, field: new_value }`:

```rust
let ada = { name: "Ada", age: 36 };
let older = { ...ada, age: ada.age + 1 };
```

For explicit in-place mutation of a record field, mark the field `mut`:

```rust
type Counter = {
    mut count: Int,
};

let c = { count: 0 };
c.count = c.count + 1;
```

Attempting to mutate an immutable field fails at compile time with `E0019`.

## Algebraic Data Types (Sum Types) & Generics

Variants model choices where each branch can carry typed payloads:

```rust
pub type Tree<T> =
    | Leaf
    | Node(Tree<T>, T, Tree<T>);

pub fn sum_tree(t: Tree<Int>) -> Int {
    match t {
        Leaf => 0,
        Node(left, val, right) => sum_tree(left) + val + sum_tree(right),
    }
}
```

## Exhaustive Pattern Matching

XCaml supports rich ML patterns: literals, tuples, variants, record destructuring (`{ name, .. }`), list cons patterns (`[head, ..tail]`), or-patterns (`A | B`), `as` bindings, and `if` guards:

```rust
fn describe_list(xs: List<Int>) -> String {
    match xs {
        [] => "empty",
        [x] if x > 100 => "large singleton",
        [x] => "singleton: " ++ int_to_string(x),
        [head, ..rest] => "starts with " ++ int_to_string(head),
    }
}
```

Missing cases emit `W0001` (non-exhaustive match) and unreachable arms emit `W0002`.
