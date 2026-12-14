# 7. The Batteries-Included Standard Library

Inspired by Go's standard library, XCaml ships with **18 cohesive `std::*` modules written in XCaml itself** (compiled into `xcaml_std.cmxa` and linked automatically). You don't need third-party packages just to parse JSON, manipulate file paths, encode hex/base64, spawn subprocesses, or talk over TCP.

## Module Reference

| Module | Purpose | Highlights |
|---|---|---|
| `std::option` | Optional values | `is_some`, `unwrap_or`, `map`, `and_then`, `filter`, `to_result` |
| `std::result` | Fallible results | `is_ok`, `unwrap_or`, `map`, `map_err`, `and_then`, `to_option` |
| `std::list` | Immutable linked lists | `map`, `filter`, `fold`, `flat_map`, `zip`, `enumerate`, `take`, `drop`, `range`, `sort`, `dedup` |
| `std::string` | Text utilities | `trim`, `split`, `lines`, `join`, `replace`, `repeat`, `pad_left`, `contains`, `index_of`, `to_int`, `to_float` |
| `std::math` | Numeric math | `abs`, `min`, `max`, `clamp`, `pow`, `gcd`, `lcm`, `sqrt`, `sin`, `cos`, `pi`, `e` |
| `std::convert` | Safe conversions | `int_to_int64`, `int_to_uint64`, `int_to_uint32`, `uint64_to_int`, `int_to_float` |
| `std::path` | File path utilities | `join`, `basename`, `dirname`, `extension`, `is_absolute`, `normalize` |
| `std::json` | JSON parser & serializer | `parse`, `stringify`, `get`, `as_string`, `as_number`, `as_bool`, `as_array` |
| `std::encoding` | Binary encodings | `hex_encode`, `hex_decode`, `base64_encode`, `base64_decode` |
| `std::collections` | Mutable maps | `new_map`, `insert`, `get`, `contains`, `remove`, `keys`, `entries`, `length` |
| `std::io` | Console I/O | `println`, `print`, `eprintln`, `read_line` |
| `std::fs` | Filesystem | `read_to_string`, `write_string`, `append_string`, `exists`, `is_dir`, `list_dir`, `mkdir_all`, `copy_file`, `remove_file` |
| `std::env` | Environment & CLI args | `args`, `get`, `get_or`, `cwd`, `home_dir`, `temp_dir`, `os_name` |
| `std::time` | Clocks & sleep | `now_unix_secs`, `now_unix_millis`, `monotonic_ms`, `elapsed_ms`, `sleep_ms` |
| `std::process` | Subprocesses | `run`, `capture` (returns `Result<Output, String>`), `exit` |
| `std::net` | Networking | `tcp_connect`, `tcp_listen`, `tcp_accept`, `tcp_read`, `tcp_write`, `tcp_read_all`, `http_get` |
| `std::sync` | Multicore concurrency | `spawn`, `join`, `atomic_new/get/set/fetch_add`, `mutex_new/mutex_protect` |
| `std::testing` | Test assertions | `assert`, `assert_eq`, `assert_ne`, `fail` |

## Example: JSON + Base64 + Path in Pure XCaml

```rust
use std::encoding;
use std::json;
use std::option;
use std::path;

fn main() {
    let raw = "{\"name\":\"xcaml\",\"stars\":42}";
    match json::parse(raw) {
        Ok(doc) => {
            let name = option::unwrap_or(
                option::and_then(json::get(doc, "name"), json::as_string),
                "unknown",
            );
            let encoded = encoding::base64_encode(name);
            let p = path::normalize("/usr/local/../bin/xcaml");
            println(name ++ " -> " ++ encoded ++ " @ " ++ p);
        },
        Err(e) => eprintln("parse failed: " ++ e),
    }
}
```
