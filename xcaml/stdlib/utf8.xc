/// Standard library `std::utf8` — RFC 3629 UTF-8 encoding, decoding, and validation
/// translated from Go's `unicode/utf8` in pure XCaml.
use std::list;

/// The Unicode replacement character U+FFFD, returned for invalid UTF-8 sequences.
pub let replacement_char: Int = 0xFFFD;

/// Returns the number of bytes required to encode `cp` in UTF-8 (1..4),
/// or `-1` if `cp` is not a valid Unicode scalar value.
pub fn rune_len(cp: Int) -> Int {
    if cp < 0 {
        -1
    } else if cp <= 0x7F {
        1
    } else if cp <= 0x7FF {
        2
    } else if cp >= 0xD800 && cp <= 0xDFFF {
        -1
    } else if cp <= 0xFFFF {
        3
    } else if cp <= 0x10FFFF {
        4
    } else {
        -1
    }
}

/// Reports whether `cp` is a valid Unicode scalar value (can be legally encoded as UTF-8).
pub fn valid_rune(cp: Int) -> Bool {
    rune_len(cp) > 0
}

fn is_cont(b: Int) -> Bool {
    rt::bit_and(b, 0xC0) == 0x80
}

/// Strictly decodes one RFC 3629 UTF-8 scalar value at byte `offset`.
/// Returns `None` on out-of-bounds or any malformed byte sequence.
fn decode_rune_strict(s: String, offset: Int) -> Option<(Int, Int)> {
    let n = rt::str_len(s);
    if offset < 0 || offset >= n {
        None
    } else {
        let b0 = rt::str_byte_at(s, offset);
        if b0 < 0x80 {
            Some((b0, 1))
        } else if b0 >= 0xC2 && b0 <= 0xDF {
            if offset + 1 >= n {
                None
            } else {
                let b1 = rt::str_byte_at(s, offset + 1);
                if !is_cont(b1) {
                    None
                } else {
                    let cp = rt::bit_or(
                        rt::bit_shl(rt::bit_and(b0, 0x1F), 6),
                        rt::bit_and(b1, 0x3F),
                    );
                    Some((cp, 2))
                }
            }
        } else if b0 >= 0xE0 && b0 <= 0xEF {
            if offset + 2 >= n {
                None
            } else {
                let b1 = rt::str_byte_at(s, offset + 1);
                let b2 = rt::str_byte_at(s, offset + 2);
                let b1_ok = if b0 == 0xE0 {
                    b1 >= 0xA0 && b1 <= 0xBF
                } else if b0 == 0xED {
                    b1 >= 0x80 && b1 <= 0x9F
                } else {
                    is_cont(b1)
                };
                if !b1_ok || !is_cont(b2) {
                    None
                } else {
                    let cp = rt::bit_or(
                        rt::bit_or(
                            rt::bit_shl(rt::bit_and(b0, 0x0F), 12),
                            rt::bit_shl(rt::bit_and(b1, 0x3F), 6),
                        ),
                        rt::bit_and(b2, 0x3F),
                    );
                    Some((cp, 3))
                }
            }
        } else if b0 >= 0xF0 && b0 <= 0xF4 {
            if offset + 3 >= n {
                None
            } else {
                let b1 = rt::str_byte_at(s, offset + 1);
                let b2 = rt::str_byte_at(s, offset + 2);
                let b3 = rt::str_byte_at(s, offset + 3);
                let b1_ok = if b0 == 0xF0 {
                    b1 >= 0x90 && b1 <= 0xBF
                } else if b0 == 0xF4 {
                    b1 >= 0x80 && b1 <= 0x8F
                } else {
                    is_cont(b1)
                };
                if !b1_ok || !is_cont(b2) || !is_cont(b3) {
                    None
                } else {
                    let cp = rt::bit_or(
                        rt::bit_or(
                            rt::bit_shl(rt::bit_and(b0, 0x07), 18),
                            rt::bit_shl(rt::bit_and(b1, 0x3F), 12),
                        ),
                        rt::bit_or(
                            rt::bit_shl(rt::bit_and(b2, 0x3F), 6),
                            rt::bit_and(b3, 0x3F),
                        ),
                    );
                    Some((cp, 4))
                }
            }
        } else {
            None
        }
    }
}

/// Decodes one UTF-8 scalar value at byte `offset`, returning `Some((codepoint, byte_width))`.
/// Rejects overlong encodings, UTF-16 surrogates (`0xD800..0xDFFF`), and values `> 0x10FFFF`,
/// returning `Some((0xFFFD, 1))` on malformed bytes when `offset < len`, or `None` when out of bounds.
pub fn decode_rune(s: String, offset: Int) -> Option<(Int, Int)> {
    let n = rt::str_len(s);
    if offset < 0 || offset >= n {
        None
    } else {
        match decode_rune_strict(s, offset) {
            Some(res) => Some(res),
            None => Some((replacement_char, 1)),
        }
    }
}

fn push_rune(buf: rt::Buffer, cp: Int) -> Unit {
    let r = if rune_len(cp) < 0 { replacement_char } else { cp };
    if r <= 0x7F {
        rt::buf_push_byte(buf, r);
    } else if r <= 0x7FF {
        rt::buf_push_byte(buf, rt::bit_or(0xC0, rt::bit_shr(r, 6)));
        rt::buf_push_byte(buf, rt::bit_or(0x80, rt::bit_and(r, 0x3F)));
    } else if r <= 0xFFFF {
        rt::buf_push_byte(buf, rt::bit_or(0xE0, rt::bit_shr(r, 12)));
        rt::buf_push_byte(buf, rt::bit_or(0x80, rt::bit_and(rt::bit_shr(r, 6), 0x3F)));
        rt::buf_push_byte(buf, rt::bit_or(0x80, rt::bit_and(r, 0x3F)));
    } else {
        rt::buf_push_byte(buf, rt::bit_or(0xF0, rt::bit_shr(r, 18)));
        rt::buf_push_byte(buf, rt::bit_or(0x80, rt::bit_and(rt::bit_shr(r, 12), 0x3F)));
        rt::buf_push_byte(buf, rt::bit_or(0x80, rt::bit_and(rt::bit_shr(r, 6), 0x3F)));
        rt::buf_push_byte(buf, rt::bit_or(0x80, rt::bit_and(r, 0x3F)));
    }
}

/// Encodes a Unicode codepoint into 1..4 UTF-8 bytes.
/// Invalid codepoints (negative, surrogates, or `> 0x10FFFF`) encode as `U+FFFD`.
pub fn encode_rune(cp: Int) -> String {
    let buf = rt::buf_new(4);
    push_rune(buf, cp);
    rt::buf_contents(buf)
}

/// Reports whether `s` consists entirely of valid RFC 3629 UTF-8 byte sequences.
pub fn valid(s: String) -> Bool {
    let n = rt::str_len(s);
    let mut i = 0;
    let mut ok = true;
    while i < n && ok {
        match decode_rune_strict(s, i) {
            Some((_, width)) => {
                i = i + width;
            },
            None => {
                ok = false;
            },
        }
    }
    ok
}

/// Returns the number of Unicode codepoints (runes) in `s`.
/// Each invalid byte counts as one replacement rune (`U+FFFD`).
pub fn rune_count(s: String) -> Int {
    let n = rt::str_len(s);
    let mut i = 0;
    let mut count = 0;
    while i < n {
        match decode_rune(s, i) {
            Some((_, width)) => {
                count = count + 1;
                i = i + width;
            },
            None => {
                i = n;
            },
        }
    }
    count
}

/// Decodes all Unicode codepoints in `s` into a list of integer scalar values.
pub fn runes(s: String) -> List<Int> {
    let n = rt::str_len(s);
    let mut i = 0;
    let mut acc: List<Int> = [];
    while i < n {
        match decode_rune(s, i) {
            Some((cp, width)) => {
                acc = list::cons(cp, acc);
                i = i + width;
            },
            None => {
                i = n;
            },
        }
    }
    list::rev(acc)
}

/// Encodes a list of Unicode codepoints back into a UTF-8 string.
pub fn from_runes(rs: List<Int>) -> String {
    let buf = rt::buf_new(list::length(rs) * 2);
    list::for_each(rs, (cp) => {
        push_rune(buf, cp);
    });
    rt::buf_contents(buf)
}

/// Reports whether every byte in `s` is 7-bit ASCII (`0x00..0x7F`).
pub fn is_ascii(s: String) -> Bool {
    let n = rt::str_len(s);
    let mut i = 0;
    let mut ok = true;
    while i < n && ok {
        if rt::str_byte_at(s, i) >= 0x80 {
            ok = false;
        } else {
            i = i + 1;
        }
    }
    ok
}
