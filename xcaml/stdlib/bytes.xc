// std::bytes — Byte manipulation & binary endian codecs (Go `bytes` + `encoding/binary`)
// Note: XCaml String values are arbitrary immutable byte sequences (like Go `string`/`[]byte`).

use std::list;

pub fn len(b: String) -> Int { rt::str_len(b) }
pub fn is_empty(b: String) -> Bool { rt::str_len(b) == 0 }

pub fn byte_at(b: String, i: Int) -> Option<Int> {
    if i < 0 || i >= rt::str_len(b) { None }
    else { Some(rt::str_byte_at(b, i)) }
}

pub fn to_list(b: String) -> List<Int> {
    let n = rt::str_len(b);
    let mut i = n - 1;
    let mut acc = [];
    while i >= 0 {
        acc = rt::list_cons(rt::str_byte_at(b, i), acc);
        i = i - 1;
    }
    acc
}

pub fn from_list(xs: List<Int>) -> String {
    let buf = rt::buf_new(list::length(xs));
    list::for_each(xs, (v) => rt::buf_push_byte(buf, v));
    rt::buf_contents(buf)
}

pub fn repeat_byte(byte_val: Int, count: Int) -> String {
    if count <= 0 { "" }
    else {
        let buf = rt::buf_new(count);
        let mut i = 0;
        while i < count {
            rt::buf_push_byte(buf, byte_val);
            i = i + 1;
        }
        rt::buf_contents(buf)
    }
}

pub fn index_byte(b: String, target: Int) -> Option<Int> {
    let n = rt::str_len(b);
    let t = rt::bit_and(target, 255);
    let mut i = 0;
    let mut found = -1;
    while i < n && found < 0 {
        if rt::str_byte_at(b, i) == t {
            found = i;
        }
        i = i + 1;
    }
    if found < 0 { None } else { Some(found) }
}

pub fn equal(a: String, b: String) -> Bool { a == b }

pub fn concat(parts: List<String>) -> String { rt::str_join("", parts) }

pub fn xor(a: String, b: String) -> Result<String, String> {
    let n = rt::str_len(a);
    if n != rt::str_len(b) {
        Err("bytes::xor: lengths differ")
    } else {
        let buf = rt::buf_new(n);
        let mut i = 0;
        while i < n {
            rt::buf_push_byte(buf, rt::bit_xor(rt::str_byte_at(a, i), rt::str_byte_at(b, i)));
            i = i + 1;
        }
        Ok(rt::buf_contents(buf))
    }
}

// ======================================================================
// Binary encoding/decoding (Go `encoding/binary`: BigEndian & LittleEndian)
// ======================================================================

pub fn put_u16_be(v: Int) -> String {
    let buf = rt::buf_new(2);
    rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(v, 8), 255));
    rt::buf_push_byte(buf, rt::bit_and(v, 255));
    rt::buf_contents(buf)
}

pub fn put_u16_le(v: Int) -> String {
    let buf = rt::buf_new(2);
    rt::buf_push_byte(buf, rt::bit_and(v, 255));
    rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(v, 8), 255));
    rt::buf_contents(buf)
}

pub fn get_u16_be(b: String, offset: Int) -> Option<Int> {
    if offset < 0 || offset + 2 > rt::str_len(b) { None }
    else {
        let hi = rt::str_byte_at(b, offset);
        let lo = rt::str_byte_at(b, offset + 1);
        Some(rt::bit_or(rt::bit_shl(hi, 8), lo))
    }
}

pub fn get_u16_le(b: String, offset: Int) -> Option<Int> {
    if offset < 0 || offset + 2 > rt::str_len(b) { None }
    else {
        let lo = rt::str_byte_at(b, offset);
        let hi = rt::str_byte_at(b, offset + 1);
        Some(rt::bit_or(rt::bit_shl(hi, 8), lo))
    }
}

pub fn put_u32_be(v: UInt32) -> String {
    let buf = rt::buf_new(4);
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(rt::u32_shr(v, 24), 255u32)));
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(rt::u32_shr(v, 16), 255u32)));
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(rt::u32_shr(v, 8), 255u32)));
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(v, 255u32)));
    rt::buf_contents(buf)
}

pub fn put_u32_le(v: UInt32) -> String {
    let buf = rt::buf_new(4);
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(v, 255u32)));
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(rt::u32_shr(v, 8), 255u32)));
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(rt::u32_shr(v, 16), 255u32)));
    rt::buf_push_byte(buf, rt::u32_to_int(rt::u32_and(rt::u32_shr(v, 24), 255u32)));
    rt::buf_contents(buf)
}

pub fn get_u32_be(b: String, offset: Int) -> Option<UInt32> {
    if offset < 0 || offset + 4 > rt::str_len(b) { None }
    else {
        let b0 = rt::u32_shl(rt::u32_of_int(rt::str_byte_at(b, offset)), 24);
        let b1 = rt::u32_shl(rt::u32_of_int(rt::str_byte_at(b, offset + 1)), 16);
        let b2 = rt::u32_shl(rt::u32_of_int(rt::str_byte_at(b, offset + 2)), 8);
        let b3 = rt::u32_of_int(rt::str_byte_at(b, offset + 3));
        Some(rt::u32_or(rt::u32_or(b0, b1), rt::u32_or(b2, b3)))
    }
}

pub fn get_u32_le(b: String, offset: Int) -> Option<UInt32> {
    if offset < 0 || offset + 4 > rt::str_len(b) { None }
    else {
        let b0 = rt::u32_of_int(rt::str_byte_at(b, offset));
        let b1 = rt::u32_shl(rt::u32_of_int(rt::str_byte_at(b, offset + 1)), 8);
        let b2 = rt::u32_shl(rt::u32_of_int(rt::str_byte_at(b, offset + 2)), 16);
        let b3 = rt::u32_shl(rt::u32_of_int(rt::str_byte_at(b, offset + 3)), 24);
        Some(rt::u32_or(rt::u32_or(b0, b1), rt::u32_or(b2, b3)))
    }
}

pub fn put_u64_be(v: UInt64) -> String {
    let buf = rt::buf_new(8);
    let mut shift = 56;
    while shift >= 0 {
        let byte = rt::u64_to_int(rt::u64_and(rt::u64_shr(v, shift), 255u64));
        rt::buf_push_byte(buf, byte);
        shift = shift - 8;
    }
    rt::buf_contents(buf)
}

pub fn put_u64_le(v: UInt64) -> String {
    let buf = rt::buf_new(8);
    let mut shift = 0;
    while shift <= 56 {
        let byte = rt::u64_to_int(rt::u64_and(rt::u64_shr(v, shift), 255u64));
        rt::buf_push_byte(buf, byte);
        shift = shift + 8;
    }
    rt::buf_contents(buf)
}

pub fn get_u64_be(b: String, offset: Int) -> Option<UInt64> {
    if offset < 0 || offset + 8 > rt::str_len(b) { None }
    else {
        let mut acc = 0u64;
        let mut i = 0;
        while i < 8 {
            let v = rt::u64_of_int(rt::str_byte_at(b, offset + i));
            acc = rt::u64_or(rt::u64_shl(acc, 8), v);
            i = i + 1;
        }
        Some(acc)
    }
}

pub fn get_u64_le(b: String, offset: Int) -> Option<UInt64> {
    if offset < 0 || offset + 8 > rt::str_len(b) { None }
    else {
        let mut acc = 0u64;
        let mut i = 7;
        while i >= 0 {
            let v = rt::u64_of_int(rt::str_byte_at(b, offset + i));
            acc = rt::u64_or(rt::u64_shl(acc, 8), v);
            i = i - 1;
        }
        Some(acc)
    }
}
