# 7. The Batteries-Included Standard Library

Inspired by Go's batteries-included practicality and Rust's type-safe collections, XCaml ships with **62 pure-XCaml `std::*` modules organized into 13 hierarchical namespaces** under `stdlib/<category>/*.xc` (compiled into `xcaml_std.cmxa` and linked automatically). Both full nested imports (`use std::crypto::ed25519;`, `use std::collections::numarray;`, `use std::encoding::toml;`) and ergonomic top-level aliases (`use std::json;`, `use std::list;`) resolve cleanly.

## Module Reference (62 Modules across 13 Namespaces)

### `std::core::*` & `std::collections::*`

| Module | Equivalent | Highlights |
|---|---|---|
| `std::core::option` (`std::option`) | Rust `Option` | `is_some`, `unwrap_or`, `unwrap_or_else`, `map`, `map_or`, `and_then`, `or_else`, `ok_or`, `zip`, `flatten`, `xor` |
| `std::core::result` (`std::result`) | Rust `Result` | `is_ok`, `unwrap_or`, `unwrap_or_else`, `map`, `map_err`, `map_or`, `and_then`, `or_else`, `flatten`, `transpose`, `ok`, `err` |
| `std::core::iter` (`std::iter`) | Rust `Iterator` | `chunk`, `windows`, `partition`, `group_by`, `zip_with`, `unzip`, `find_map`, `filter_map`, `position`, `take_while`, `skip_while`, `min_by`, `max_by`, `scan`, `intersperse`, `step_by` |
| `std::core::convert` (`std::convert`) | `strconv` | Checked & infallible conversions across `Int`, `Int64`, `UInt64`, `UInt32`, `Float`, `String` |
| `std::collections::list` (`std::list`) | `slices` | `map`, `filter`, `fold`, `flat_map`, `zip`, `enumerate`, `take`, `drop`, `range`, `sort`, `dedup` |
| `std::collections::vec` (`std::vec`) | Rust `Vec<T>` | Resizable array: `new`, `with_capacity`, `from_list`, `push`, `pop`, `get`, `set`, `reverse`, `map`, `filter`, `fold`, `slice`, `sort_by` |
| `std::collections::hashmap` (`std::collections`) | Rust `HashMap` | `new_map`, `insert`, `get`, `contains`, `remove`, `keys`, `entries`, `length` |
| `std::collections::hashset` (`std::hashset`) | Rust `HashSet` | `new`, `from_list`, `insert`, `remove`, `contains`, `union`, `intersection`, `difference`, `is_subset` |
| `std::collections::deque` (`std::deque`) | Rust `VecDeque` | O(1) circular ring buffer: `push_front`, `push_back`, `pop_front`, `pop_back`, `front`, `back`, `get` |
| `std::collections::heap` (`std::heap`) | Rust `BinaryHeap` / Go `container/heap` | Priority queue: `new(cmp)`, `min_int_heap`, `max_int_heap`, `push`, `pop`, `peek`, `to_sorted_list` |
| `std::collections::numarray` (`std::numarray`) | Unboxed `Bigarray` / Rust slices | Contiguous zero-GC-scan `U32Array`, `U64Array`, `I64Array`, `F64Array` with bounds-checked (`Option`/`Result`) and `_unchecked` accessors |

### `std::io::*`, `std::os::*` & `std::sync::*`

| Module | Equivalent | Highlights |
|---|---|---|
| `std::io::bufio` (`std::bufio`) | Rust `BufReader`/`BufWriter` + Go `bufio` | `reader_from_string`, `reader_from_file`, `read_line`, `read_until`, `scan_lines`, `scan_words`, `writer_new`, `write_line`, `flush_to_file` |
| `std::sync` | Go `sync` / Rust `std::sync` | `Domain` (`spawn`/`join`), `Atomic`, `Mutex`, `WaitGroup`, `Once`, `RwLock<T>` |
| `std::sync::chan` (`std::chan`) | Go `chan T` | Multicore buffered & unbuffered synchronous rendezvous channels (`make`, `send`, `try_send`, `recv`, `try_recv`, `close`, `drain`) |
| `std::sync::context` (`std::context`) | Go `context` | `background`, `with_cancel`, `with_deadline_ms`, `with_timeout_ms`, `with_value`, `cancel`, `err`, `is_done`, `value` |
| `std::os::time` (`std::time`) | Go `time` / Rust `Duration` | `now_unix_secs`, `monotonic_ms`, `sleep_ms`, `Duration` (`from_secs`/`from_mins`/`from_hours`), UTC RFC 3339 `DateTime` (`from_unix_secs`, `to_unix_secs`, `format_rfc3339`, `parse_rfc3339`) |

### Core, Text & Data Formats

| Module | Go Equivalent | Highlights |
|---|---|---|
| `std::option` | — | `is_some`, `unwrap_or`, `map`, `and_then`, `filter`, `to_result` |
| `std::result` | `errors` | `is_ok`, `unwrap_or`, `map`, `map_err`, `and_then`, `to_option` |
| `std::list` | `slices` | `map`, `filter`, `fold`, `flat_map`, `zip`, `enumerate`, `take`, `drop`, `range`, `sort`, `dedup` |
| `std::string` | `strings` / `strconv` | `trim`, `split`, `lines`, `join`, `replace`, `repeat`, `pad_left`, `contains`, `index_of`, `to_int`, `to_float` |
| `std::bytes` | `bytes` / `encoding/binary` | `to_list`, `from_list`, `xor`, `index_byte`, `put_u16/u32/u64_be/le`, `get_u16/u32/u64_be/le` |
| `std::fmt` | `fmt` | `sprintf` (`%s`, `%d`, `%f`, `%b`, `%x`, `%X`, `%q`, `%%`), `printf`, `println_fmt`, `quote` |
| `std::json` | `encoding/json` | Pure-XCaml `parse`, `stringify`, `Json` ADT, `get`, `as_string`, `as_number`, `as_bool`, `as_array` |
| `std::csv` | `encoding/csv` | Pure-XCaml RFC 4180 `parse`, `parse_with_delimiter`, `stringify`, `stringify_row` |
| `std::encoding` | `encoding/hex`, `encoding/base64` | Pure-XCaml `hex_encode`/`hex_decode`, RFC 4648 `base64_encode`/`base64_decode` |
| `std::encoding::base32` (`std::base32`) | `encoding/base32` | RFC 4648 Base32 `encode`, `encode_no_pad`, `decode` |
| `std::encoding::pem` (`std::pem`) | `encoding/pem` | RFC 7468 PEM `encode`, `decode`, `decode_all` |
| `std::encoding::asn1` (`std::asn1`) | `encoding/asn1` | ASN.1 DER `decode`, `encode`, `DerValue` ADT (OIDs, sequences, sets, context tags) |
| `std::encoding::toml` (`std::toml`) | Rust `toml` | Pure-XCaml TOML `parse`, `get`, `get_path`, `stringify` |
| `std::encoding::xml` (`std::xml`) | `encoding/xml` | Pure-XCaml XML DOM `parse`, `attr`, `find_child`, `text_content`, `stringify` |
| `std::encoding::png` (`std::png`) | `image/png` | Pure-XCaml RGBA/RGB PNG `new_rgba`, `get_pixel`, `encode`, `decode` (all 5 PNG filters) |
| `std::text::tabwriter` (`std::tabwriter`) | `text/tabwriter` | Elastic column alignment `format_rows`, `format_tsv` |
| `std::regex` | `regexp` | Pure-XCaml `compile`, `is_match`, `find`, `find_all`, `replace_all`, `split` |
| `std::utf8` | `unicode/utf8` | Strict RFC 3629 `valid`, `decode_rune`, `encode_rune`, `rune_count`, `runes`, `from_runes` |
| `std::html` | `html` | `escape_string`, `unescape_string` (named + decimal/hex numeric entities) |
| `std::template` | `text/template`, `html/template` | `render` & auto-escaping `render_html` (`{{ .path }}`, `if`/`else`, `range`, `raw`, comments) |
| `std::compress` | `compress/flate`, `gzip`, `zlib` | Pure-XCaml RFC 1951 DEFLATE (LZ77 + fixed/dynamic Huffman), RFC 1950 ZLIB, RFC 1952 GZIP |
| `std::archive` | `archive/tar`, `archive/zip` | Pure-XCaml POSIX ustar `tar_create`/`tar_extract` and DEFLATE `zip_create`/`zip_extract` |

### Cryptography, Hashing, Numerics & Algorithms

| Module | Go Equivalent | Highlights |
|---|---|---|
| `std::crypto` | `crypto/sha256`, `hmac`, `subtle`, `rand` | FIPS 180-4 `sha256_bytes`/`sha256_hex`, RFC 2104 `hmac_sha256_bytes`/`hmac_sha256_hex`, `constant_time_eq`, `random_bytes`/`random_hex`, `uuid_v4` |
| `std::crypto::sha512` (`std::sha512`) | `crypto/sha512` | FIPS 180-4 `sha512_bytes`/`sha512_hex`, `sha384_bytes`/`sha384_hex`, RFC 2104 `hmac_sha512_*` |
| `std::crypto::x25519` (`std::x25519`) | `crypto/ecdh` | RFC 7748 X25519 `scalar_mult`, `public_key`, `generate_keypair` |
| `std::crypto::ed25519` (`std::ed25519`) | `crypto/ed25519` | RFC 8032 Ed25519 `public_key`, `sign`, `verify`, `generate_keypair` |
| `std::crypto::x509` (`std::x509`) | `crypto/x509` | X.509 v3 DER/PEM certificate parsing (`parse_der`, `parse_pem`, `subject_cn`, `oid_name`) |
| `std::math::bigint` (`std::bigint`) | `math/big` | Arbitrary-precision signed `BigInt` (`add`, `sub`, `mul`, `div_rem`, `pow`, `mod_pow`, `mod_inv`, `gcd`, Miller–Rabin `is_probable_prime`, hex/decimal/byte codecs) |
| `std::aes` | `crypto/aes`, `crypto/cipher` | FIPS 197 AES-128/192/256 `encrypt_block`/`decrypt_block`, `ctr_xor`, NIST SP 800-38D `gcm_seal`/`gcm_open` |
| `std::chacha` | `chacha20poly1305`, `hkdf`, `pbkdf2` | RFC 8439 `chacha20_block`/`chacha20_xor`, `poly1305`, `aead_seal`/`aead_open`, RFC 5869 `hkdf_sha256`, RFC 2898 `pbkdf2_hmac_sha256` |
| `std::hash` | `hash/fnv`, `crc32`, `adler32` | `fnv1a_32`, `fnv1a_64`, IEEE `crc32_ieee`, RFC 1950 `adler32` |
| `std::math` | `math` | `abs`, `min`, `max`, `clamp`, `pow`, `gcd`, `lcm`, `sqrt`, `floor`, `ceil`, `sin`, `cos`, `log`, `exp`, `pi`, `e` |
| `std::rand` | `math/rand/v2` | SplitMix64 + XorShift64\* `new_rng`, `from_time`, `next_u64`, `int_range`, `next_float`, `next_bool`, `shuffle`, `choose` |
| `std::sort` | `sort` / `slices` | `sort_ints`, `sort_floats`, `sort_strings`, `sort_by`, `is_sorted_ints`, `binary_search_int`, `binary_search_by`, `compact` |
| `std::convert` | `strconv` | Checked & infallible conversions across `Int`, `Int64`, `UInt64`, `UInt32`, `Float`, `String` |
| `std::collections` | `maps` | Mutable `HashMap`: `new_map`, `insert`, `get`, `contains`, `remove`, `keys`, `entries`, `length` |

### Networking, Web, Systems & Tooling

| Module | Go Equivalent | Highlights |
|---|---|---|
| `std::url` | `net/url` | RFC 3986 `parse`, `to_string`, `effective_port`, `query_escape`, `query_unescape`, `parse_query`, `encode_query` |
| `std::http` | `net/http` | HTTP/1.1 `get`, `post`, `request`, `serve_once`, `serve`, `Router` (`:param` extraction), cookies, RFC 9112 `decode_chunked`, `text_response`, `json_response` |
| `std::net::netip` (`std::netip`) | `net/netip` / Rust `IpAddr` | Type-safe `IpAddr` (`V4`/`V6`), CIDR `Prefix`, `parse_addr`, `parse_prefix`, `prefix_contains`, `is_private`, `is_loopback` |
| `std::net::mime` (`std::mime`) | `mime`, `mime/multipart` | `type_by_extension`, `parse_media_type`, `parse_multipart`, `format_multipart` |
| `std::net::websocket` (`std::websocket`) | RFC 6455 WebSocket | `accept_key` (SHA-1), `encode_frame`, `decode_frame` (masked & unmasked) |
| `std::io::glob` (`std::glob`) | `path/filepath.Glob` | Globstar `**` `match_pattern`, recursive `walk`, `glob_dir` |
| `std::net` | `net` | `tcp_connect`, `tcp_listen`, `tcp_accept`, `tcp_read`, `tcp_write`, `tcp_read_all`, `tcp_close`, `http_get` |
| `std::path` | `path/filepath` | `join`, `basename`, `dirname`, `extension`, `is_absolute`, `normalize` |
| `std::fs` | `os` | `read_to_string`, `write_string`, `append_string`, `exists`, `is_dir`, `list_dir`, `mkdir_all`, `copy_file`, `remove_file` |
| `std::io` | `io` | `println`, `print`, `eprintln`, `read_line` |
| `std::env` | `os` | `args`, `get`, `get_or`, `cwd`, `home_dir`, `temp_dir`, `os_name` |
| `std::flag` | `flag` | CLI argument parsing: `parse`, `get_string`, `get_int`, `get_bool`, `has`, `args` |
| `std::log` | `log` / `log/slog` | Structured logging: `new_logger`, `set_level`, `debug`, `info`, `warn`, `error`, `log_fields`, `format_entry` |
| `std::time` | `time` | `now_unix_secs`, `now_unix_millis`, `monotonic_ms`, `elapsed_ms`, `sleep_ms` |
| `std::process` | `os/exec` | `run`, `capture` (returns `Result<Output, String>`), `exit` |
| `std::sync` | `sync` | Native OCaml 5.5 multicore `spawn`, `join`, `atomic_*`, `mutex_*` |
| `std::chan` | Go `chan T` | Multicore buffered & unbuffered synchronous rendezvous channels (`make`, `send`, `try_send`, `recv`, `try_recv`, `close`, `drain`) |
| `std::context` | `context` | `background`, `with_cancel`, `with_deadline_ms`, `with_timeout_ms`, `with_value`, `cancel`, `err`, `is_done`, `value` |
| `std::testing` | `testing` | `assert`, `assert_eq`, `assert_ne`, `fail` |

## Example: Crypto, JSON, HTTP & Regex in Pure XCaml

```rust
use std::crypto;
use std::fmt;
use std::json;
use std::regex;

fn main() {
    let digest = crypto::sha256_hex("hello xcaml");
    let mac = crypto::hmac_sha256_hex("secret-key", digest);
    fmt::println_fmt("sha256=%s\nhmac=%s", [fmt::Str(digest), fmt::Str(mac)]);

    match regex::compile("[a-z]+-[0-9]+") {
        Ok(re) => {
            let clean = regex::replace_all(re, "build: xcaml-2026 ready", "<TAG>");
            println(clean);
        },
        Err(e) => eprintln("regex error: " ++ e),
    }

    match json::parse("{\"lang\":\"XCaml\",\"modules\":30}") {
        Ok(doc) => println(json::stringify(doc)),
        Err(e) => eprintln("json error: " ++ e),
    }
}
```
