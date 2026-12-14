/// Standard library `std::html` — HTML escaping and entity unescaping
/// translated from Go's `html` package in pure XCaml.
use std::utf8;

/// Escapes special HTML characters:
/// `&` -> `&amp;`, `<` -> `&lt;`, `>` -> `&gt;`, `"` -> `&quot;`, `'` -> `&#39;`.
pub fn escape_string(s: String) -> String {
    let n = rt::str_len(s);
    let buf = rt::buf_new(n);
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        match c {
            '&' => rt::buf_push_str(buf, "&amp;"),
            '<' => rt::buf_push_str(buf, "&lt;"),
            '>' => rt::buf_push_str(buf, "&gt;"),
            '"' => rt::buf_push_str(buf, "&quot;"),
            '\'' => rt::buf_push_str(buf, "&#39;"),
            _ => rt::buf_push_char(buf, c),
        }
        i = i + 1;
    }
    rt::buf_contents(buf)
}

fn dec_digit(b: Int) -> Option<Int> {
    if b >= 48 && b <= 57 {
        Some(b - 48)
    } else {
        None
    }
}

fn hex_digit(b: Int) -> Option<Int> {
    if b >= 48 && b <= 57 {
        Some(b - 48)
    } else if b >= 65 && b <= 70 {
        Some(b - 55)
    } else if b >= 97 && b <= 102 {
        Some(b - 87)
    } else {
        None
    }
}

fn decode_named_entity(name: String) -> Option<String> {
    match name {
        "amp" => Some("&"),
        "lt" => Some("<"),
        "gt" => Some(">"),
        "quot" => Some("\""),
        "apos" => Some("'"),
        "nbsp" => Some(utf8::encode_rune(0x00A0)),
        "copy" => Some(utf8::encode_rune(0x00A9)),
        "reg" => Some(utf8::encode_rune(0x00AE)),
        "trade" => Some(utf8::encode_rune(0x2122)),
        "mdash" => Some(utf8::encode_rune(0x2014)),
        "ndash" => Some(utf8::encode_rune(0x2013)),
        "hellip" => Some(utf8::encode_rune(0x2026)),
        "bull" => Some(utf8::encode_rune(0x2022)),
        "euro" => Some(utf8::encode_rune(0x20AC)),
        "laquo" => Some(utf8::encode_rune(0x00AB)),
        "raquo" => Some(utf8::encode_rune(0x00BB)),
        "lsquo" => Some(utf8::encode_rune(0x2018)),
        "rsquo" => Some(utf8::encode_rune(0x2019)),
        "ldquo" => Some(utf8::encode_rune(0x201C)),
        "rdquo" => Some(utf8::encode_rune(0x201D)),
        "times" => Some(utf8::encode_rune(0x00D7)),
        "divide" => Some(utf8::encode_rune(0x00F7)),
        _ => None,
    }
}

fn decode_numeric_entity(body: String) -> Option<String> {
    let n = rt::str_len(body);
    if n == 0 {
        None
    } else {
        let first = rt::str_byte_at(body, 0);
        let is_hex = first == 120 || first == 88; // 'x' or 'X'
        let start = if is_hex { 1 } else { 0 };
        if start >= n {
            None
        } else {
            let mut i = start;
            let mut cp = 0;
            let mut ok = true;
            while i < n && ok {
                let d = if is_hex {
                    hex_digit(rt::str_byte_at(body, i))
                } else {
                    dec_digit(rt::str_byte_at(body, i))
                };
                match d {
                    Some(v) => {
                        let base = if is_hex { 16 } else { 10 };
                        // Clamp above 0x10FFFF to avoid integer overflow while
                        // still producing U+FFFD via utf8::encode_rune.
                        if cp <= 0x10FFFF {
                            cp = cp * base + v;
                        }
                        i = i + 1;
                    },
                    None => {
                        ok = false;
                    },
                }
            }
            if !ok {
                None
            } else if cp == 0 {
                Some(utf8::encode_rune(utf8::replacement_char))
            } else {
                Some(utf8::encode_rune(cp))
            }
        }
    }
}

/// Attempts to parse an HTML entity starting at `s[start]` (which must be `'&'`).
/// Returns `Some((decoded_string, next_offset))` on match, or `None` if not a valid entity.
fn try_unescape_entity(s: String, start: Int, n: Int) -> Option<(String, Int)> {
    // Scan forward for ';' within a bounded window (max 32 bytes), stopping on '&' or whitespace.
    let limit = if start + 33 < n { start + 33 } else { n };
    let mut j = start + 1;
    let mut semi = -1;
    while j < limit && semi < 0 {
        let b = rt::str_byte_at(s, j);
        if b == 59 {
            // ';'
            semi = j;
        } else if b == 38 || b == 32 || b == 9 || b == 10 || b == 13 {
            // '&' or whitespace
            j = limit;
        } else {
            j = j + 1;
        }
    }
    if semi < 0 || semi <= start + 1 {
        None
    } else {
        let body = rt::str_sub(s, start + 1, semi - start - 1);
        let decoded = if rt::str_byte_at(body, 0) == 35 {
            // '#'
            decode_numeric_entity(rt::str_sub(body, 1, rt::str_len(body) - 1))
        } else {
            decode_named_entity(body)
        };
        match decoded {
            Some(rep) => Some((rep, semi + 1)),
            None => None,
        }
    }
}

/// Unescapes named HTML entities (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&nbsp;`,
/// `&copy;`, `&mdash;`, `&ndash;`, `&hellip;`, etc.), decimal numeric character references
/// (`&#65;`), and hexadecimal numeric character references (`&#x1F600;` / `&#X1f600;`).
pub fn unescape_string(s: String) -> String {
    let n = rt::str_len(s);
    let buf = rt::buf_new(n);
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        if c == '&' {
            match try_unescape_entity(s, i, n) {
                Some((decoded, next_i)) => {
                    rt::buf_push_str(buf, decoded);
                    i = next_i;
                },
                None => {
                    rt::buf_push_char(buf, '&');
                    i = i + 1;
                },
            }
        } else {
            rt::buf_push_char(buf, c);
            i = i + 1;
        }
    }
    rt::buf_contents(buf)
}
