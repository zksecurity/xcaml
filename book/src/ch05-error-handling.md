# 5. Error Handling with `Option` and `Result`

XCaml favors explicit, statically checked error handling over uncaught exceptions.

## Optional Values: `Option<T>`

`Option<T>` has two constructors built into the prelude: `Some(value)` and `None`.

```rust
use std::option;
use std::string;

let port = option::unwrap_or(string::to_int("8080"), 3000);
```

## Recoverable Errors: `Result<T, E>`

`Result<T, E>` has two constructors built into the prelude: `Ok(value)` and `Err(error)`.

```rust
use std::fs;
use std::json;
use std::result;

fn load_config(path: String) -> Result<json::Json, String> {
    let raw = fs::read_to_string(path);
    result::and_then(raw, (text) => json::parse(text))
}
```

Combinators in `std::option` and `std::result` (`map`, `map_err`, `and_then`, `or_else`, `unwrap_or`, `unwrap_or_else`, `to_result`, `to_option`) let you build clean pipelines without deeply nested `match` blocks.

## Unrecoverable Failures: `panic`

Reserve `panic("reason")` for broken invariants or test failures (`assert`, `assert_eq`, `assert_ne`). Every fallible standard library function (`std::fs::read_to_string`, `std::json::parse`, `std::encoding::hex_decode`, `std::net::tcp_connect`) returns `Result` or `Option` instead of throwing.
