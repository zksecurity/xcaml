/// Standard library `std::encoding::base32` — RFC 4648 Base32 encoding and decoding
/// (Go `encoding/base32`-inspired) in pure XCaml.
use std::string;

let b32_chars: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

fn encode_inner(input: String, with_pad: Bool) -> String {
    let n = string::length(input);
    let buf = rt::buf_new(((n + 4) / 5) * 8);
    let mut i = 0;
    while i < n {
        let rem = n - i;
        let b0 = rt::str_byte_at(input, i);
        let b1 = if rem > 1 { rt::str_byte_at(input, i + 1) } else { 0 };
        let b2 = if rem > 2 { rt::str_byte_at(input, i + 2) } else { 0 };
        let b3 = if rem > 3 { rt::str_byte_at(input, i + 3) } else { 0 };
        let b4 = if rem > 4 { rt::str_byte_at(input, i + 4) } else { 0 };

        let c0 = rt::bit_and(rt::bit_shr(b0, 3), 31);
        let c1 = rt::bit_or(rt::bit_shl(rt::bit_and(b0, 7), 2), rt::bit_and(rt::bit_shr(b1, 6), 3));
        let c2 = rt::bit_and(rt::bit_shr(b1, 1), 31);
        let c3 = rt::bit_or(rt::bit_shl(rt::bit_and(b1, 1), 4), rt::bit_and(rt::bit_shr(b2, 4), 15));
        let c4 = rt::bit_or(rt::bit_shl(rt::bit_and(b2, 15), 1), rt::bit_and(rt::bit_shr(b3, 7), 1));
        let c5 = rt::bit_and(rt::bit_shr(b3, 2), 31);
        let c6 = rt::bit_or(rt::bit_shl(rt::bit_and(b3, 3), 3), rt::bit_and(rt::bit_shr(b4, 5), 7));
        let c7 = rt::bit_and(b4, 31);

        rt::buf_push_char(buf, rt::str_get(b32_chars, c0));
        rt::buf_push_char(buf, rt::str_get(b32_chars, c1));

        if rem > 1 {
            rt::buf_push_char(buf, rt::str_get(b32_chars, c2));
            rt::buf_push_char(buf, rt::str_get(b32_chars, c3));
        } else if with_pad {
            rt::buf_push_str(buf, "==");
        }

        if rem > 2 {
            rt::buf_push_char(buf, rt::str_get(b32_chars, c4));
        } else if with_pad {
            rt::buf_push_char(buf, '=');
        }

        if rem > 3 {
            rt::buf_push_char(buf, rt::str_get(b32_chars, c5));
            rt::buf_push_char(buf, rt::str_get(b32_chars, c6));
        } else if with_pad {
            rt::buf_push_str(buf, "==");
        }

        if rem > 4 {
            rt::buf_push_char(buf, rt::str_get(b32_chars, c7));
        } else if with_pad {
            rt::buf_push_char(buf, '=');
        }

        i = i + 5;
    }
    rt::buf_contents(buf)
}

/// Encodes `input` using standard RFC 4648 Base32 (`A-Z`, `2-7`) with `=` padding.
pub fn encode(input: String) -> String {
    encode_inner(input, true)
}

/// Encodes `input` using standard RFC 4648 Base32 (`A-Z`, `2-7`) without `=` padding.
pub fn encode_no_pad(input: String) -> String {
    encode_inner(input, false)
}

fn b32_val(c: Char) -> Option<Int> {
    let code = rt::char_code(c);
    if code >= 65 && code <= 90 {
        Some(code - 65)
    } else if code >= 50 && code <= 55 {
        Some(code - 24)
    } else {
        None
    }
}

fn is_valid_tail_len(rem: Int) -> Bool {
    rem == 0 || rem == 2 || rem == 4 || rem == 5 || rem == 7
}

/// Decodes standard RFC 4648 Base32 (both padded and unpadded forms).
pub fn decode(input: String) -> Result<String, String> {
    let clean = string::trim(input);
    let n = string::length(clean);
    if n == 0 {
        Ok("")
    } else {
        let mut pad = 0;
        while pad < n && rt::str_get(clean, n - 1 - pad) == '=' {
            pad = pad + 1;
        }
        let data_len = n - pad;
        let valid_pad =
            if pad == 0 {
                true
            } else {
                (n % 8 == 0) && (pad == 1 || pad == 3 || pad == 4 || pad == 6)
            };
        if !valid_pad {
            Err("invalid base32 padding")
        } else if !is_valid_tail_len(data_len % 8) {
            Err("invalid base32 data length")
        } else {
            let buf = rt::buf_new((data_len * 5) / 8 + 1);
            let mut i = 0;
            let mut err_msg = "";
            while i < data_len && err_msg == "" {
                let chunk = if data_len - i >= 8 { 8 } else { data_len - i };
                let mut vs_ok = true;
                let v0 = match b32_val(rt::str_get(clean, i)) {
                    Some(v) => v,
                    None => { vs_ok = false; 0 },
                };
                let v1 = match b32_val(rt::str_get(clean, i + 1)) {
                    Some(v) => v,
                    None => { vs_ok = false; 0 },
                };
                let v2 = if chunk > 2 {
                    match b32_val(rt::str_get(clean, i + 2)) {
                        Some(v) => v,
                        None => { vs_ok = false; 0 },
                    }
                } else { 0 };
                let v3 = if chunk > 3 {
                    match b32_val(rt::str_get(clean, i + 3)) {
                        Some(v) => v,
                        None => { vs_ok = false; 0 },
                    }
                } else { 0 };
                let v4 = if chunk > 4 {
                    match b32_val(rt::str_get(clean, i + 4)) {
                        Some(v) => v,
                        None => { vs_ok = false; 0 },
                    }
                } else { 0 };
                let v5 = if chunk > 5 {
                    match b32_val(rt::str_get(clean, i + 5)) {
                        Some(v) => v,
                        None => { vs_ok = false; 0 },
                    }
                } else { 0 };
                let v6 = if chunk > 6 {
                    match b32_val(rt::str_get(clean, i + 6)) {
                        Some(v) => v,
                        None => { vs_ok = false; 0 },
                    }
                } else { 0 };
                let v7 = if chunk > 7 {
                    match b32_val(rt::str_get(clean, i + 7)) {
                        Some(v) => v,
                        None => { vs_ok = false; 0 },
                    }
                } else { 0 };

                if !vs_ok {
                    err_msg = "invalid base32 character near offset " ++ int_to_string(i);
                } else {
                    let b0 = rt::bit_or(rt::bit_shl(v0, 3), rt::bit_shr(v1, 2));
                    rt::buf_push_byte(buf, b0);
                    if chunk >= 4 {
                        let b1 = rt::bit_or(
                            rt::bit_or(rt::bit_shl(rt::bit_and(v1, 3), 6), rt::bit_shl(v2, 1)),
                            rt::bit_shr(v3, 4),
                        );
                        rt::buf_push_byte(buf, b1);
                    }
                    if chunk >= 5 {
                        let b2 = rt::bit_or(rt::bit_shl(rt::bit_and(v3, 15), 4), rt::bit_shr(v4, 1));
                        rt::buf_push_byte(buf, b2);
                    }
                    if chunk >= 7 {
                        let b3 = rt::bit_or(
                            rt::bit_or(rt::bit_shl(rt::bit_and(v4, 1), 7), rt::bit_shl(v5, 2)),
                            rt::bit_shr(v6, 3),
                        );
                        rt::buf_push_byte(buf, b3);
                    }
                    if chunk == 8 {
                        let b4 = rt::bit_or(rt::bit_shl(rt::bit_and(v6, 7), 5), v7);
                        rt::buf_push_byte(buf, b4);
                    }
                    i = i + chunk;
                }
            }
            if err_msg != "" { Err(err_msg) } else { Ok(rt::buf_contents(buf)) }
        }
    }
}
