/// Standard library `std::encoding` — Go `encoding/hex` & `encoding/base64` in pure XCaml.
use std::string;

let hex_chars: String = "0123456789abcdef";
let b64_chars: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub fn hex_encode(input: String) -> String {
    let n = string::length(input);
    let buf = rt::buf_new(n * 2);
    let mut i = 0;
    while i < n {
        let b = rt::str_byte_at(input, i);
        let hi = rt::bit_and(rt::bit_shr(b, 4), 15);
        let lo = rt::bit_and(b, 15);
        rt::buf_push_char(buf, rt::str_get(hex_chars, hi));
        rt::buf_push_char(buf, rt::str_get(hex_chars, lo));
        i = i + 1;
    }
    rt::buf_contents(buf)
}

fn hex_val(c: Char) -> Option<Int> {
    let code = rt::char_code(c);
    if code >= 48 && code <= 57 {
        Some(code - 48)
    } else if code >= 97 && code <= 102 {
        Some(code - 87)
    } else if code >= 65 && code <= 70 {
        Some(code - 55)
    } else {
        None
    }
}

pub fn hex_decode(input: String) -> Result<String, String> {
    let n = string::length(input);
    if n % 2 != 0 {
        Err("hex string must have even length")
    } else {
        let buf = rt::buf_new(n / 2);
        let mut i = 0;
        let mut err_msg = "";
        while i < n && err_msg == "" {
            let h = hex_val(rt::str_get(input, i));
            let l = hex_val(rt::str_get(input, i + 1));
            match (h, l) {
                (Some(hv), Some(lv)) => {
                    rt::buf_push_byte(buf, rt::bit_or(rt::bit_shl(hv, 4), lv));
                    i = i + 2;
                },
                _ => {
                    err_msg = "invalid hex character at position " ++ int_to_string(i);
                },
            }
        }
        if err_msg != "" { Err(err_msg) } else { Ok(rt::buf_contents(buf)) }
    }
}

pub fn base64_encode(input: String) -> String {
    let n = string::length(input);
    let buf = rt::buf_new(((n + 2) / 3) * 4);
    let mut i = 0;
    while i < n {
        let b0 = rt::str_byte_at(input, i);
        let has1 = i + 1 < n;
        let has2 = i + 2 < n;
        let b1 = if has1 { rt::str_byte_at(input, i + 1) } else { 0 };
        let b2 = if has2 { rt::str_byte_at(input, i + 2) } else { 0 };
        let triple = rt::bit_or(rt::bit_or(rt::bit_shl(b0, 16), rt::bit_shl(b1, 8)), b2);
        let c0 = rt::bit_and(rt::bit_shr(triple, 18), 63);
        let c1 = rt::bit_and(rt::bit_shr(triple, 12), 63);
        let c2 = rt::bit_and(rt::bit_shr(triple, 6), 63);
        let c3 = rt::bit_and(triple, 63);
        rt::buf_push_char(buf, rt::str_get(b64_chars, c0));
        rt::buf_push_char(buf, rt::str_get(b64_chars, c1));
        if has1 { rt::buf_push_char(buf, rt::str_get(b64_chars, c2)); } else { rt::buf_push_char(buf, '='); }
        if has2 { rt::buf_push_char(buf, rt::str_get(b64_chars, c3)); } else { rt::buf_push_char(buf, '='); }
        i = i + 3;
    }
    rt::buf_contents(buf)
}

fn b64_val(c: Char) -> Option<Int> {
    let code = rt::char_code(c);
    if code >= 65 && code <= 90 {
        Some(code - 65)
    } else if code >= 97 && code <= 122 {
        Some(code - 71)
    } else if code >= 48 && code <= 57 {
        Some(code + 4)
    } else if c == '+' {
        Some(62)
    } else if c == '/' {
        Some(63)
    } else {
        None
    }
}

pub fn base64_decode(input: String) -> Result<String, String> {
    let clean = string::trim(input);
    let n = string::length(clean);
    if n % 4 != 0 {
        Err("base64 length must be a multiple of 4")
    } else {
        let buf = rt::buf_new((n / 4) * 3);
        let mut i = 0;
        let mut err_msg = "";
        while i < n && err_msg == "" {
            let ch0 = rt::str_get(clean, i);
            let ch1 = rt::str_get(clean, i + 1);
            let ch2 = rt::str_get(clean, i + 2);
            let ch3 = rt::str_get(clean, i + 3);
            match (b64_val(ch0), b64_val(ch1)) {
                (Some(v0), Some(v1)) => {
                    let pad2 = ch2 == '=';
                    let pad3 = ch3 == '=';
                    let v2_opt = if pad2 { Some(0) } else { b64_val(ch2) };
                    let v3_opt = if pad3 { Some(0) } else { b64_val(ch3) };
                    match (v2_opt, v3_opt) {
                        (Some(v2), Some(v3)) => {
                            let triple = rt::bit_or(
                                rt::bit_or(rt::bit_shl(v0, 18), rt::bit_shl(v1, 12)),
                                rt::bit_or(rt::bit_shl(v2, 6), v3),
                            );
                            rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(triple, 16), 255));
                            if !pad2 { rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(triple, 8), 255)); }
                            if !pad3 { rt::buf_push_byte(buf, rt::bit_and(triple, 255)); }
                            i = i + 4;
                        },
                        _ => { err_msg = "invalid base64 character"; },
                    }
                },
                _ => { err_msg = "invalid base64 character"; },
            }
        }
        if err_msg != "" { Err(err_msg) } else { Ok(rt::buf_contents(buf)) }
    }
}
