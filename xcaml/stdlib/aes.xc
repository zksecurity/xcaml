// std::aes — FIPS 197 AES-128/192/256, AES-CTR, and NIST SP 800-38D AES-GCM in pure XCaml
// Translated from Go `crypto/aes` and `crypto/cipher` (CTR & GCM).

use std::bytes;
use std::crypto;

// FIPS 197 Figure 7: AES S-box
let sbox: Array<Int> = rt::arr_of_list([
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
]);

// FIPS 197 Figure 14: AES Inverse S-box
let inv_sbox: Array<Int> = rt::arr_of_list([
    0x52, 0x09, 0x6a, 0xd5, 0x30, 0x36, 0xa5, 0x38, 0xbf, 0x40, 0xa3, 0x9e, 0x81, 0xf3, 0xd7, 0xfb,
    0x7c, 0xe3, 0x39, 0x82, 0x9b, 0x2f, 0xff, 0x87, 0x34, 0x8e, 0x43, 0x44, 0xc4, 0xde, 0xe9, 0xcb,
    0x54, 0x7b, 0x94, 0x32, 0xa6, 0xc2, 0x23, 0x3d, 0xee, 0x4c, 0x95, 0x0b, 0x42, 0xfa, 0xc3, 0x4e,
    0x08, 0x2e, 0xa1, 0x66, 0x28, 0xd9, 0x24, 0xb2, 0x76, 0x5b, 0xa2, 0x49, 0x6d, 0x8b, 0xd1, 0x25,
    0x72, 0xf8, 0xf6, 0x64, 0x86, 0x68, 0x98, 0x16, 0xd4, 0xa4, 0x5c, 0xcc, 0x5d, 0x65, 0xb6, 0x92,
    0x6c, 0x70, 0x48, 0x50, 0xfd, 0xed, 0xb9, 0xda, 0x5e, 0x15, 0x46, 0x57, 0xa7, 0x8d, 0x9d, 0x84,
    0x90, 0xd8, 0xab, 0x00, 0x8c, 0xbc, 0xd3, 0x0a, 0xf7, 0xe4, 0x58, 0x05, 0xb8, 0xb3, 0x45, 0x06,
    0xd0, 0x2c, 0x1e, 0x8f, 0xca, 0x3f, 0x0f, 0x02, 0xc1, 0xaf, 0xbd, 0x03, 0x01, 0x13, 0x8a, 0x6b,
    0x3a, 0x91, 0x11, 0x41, 0x4f, 0x67, 0xdc, 0xea, 0x97, 0xf2, 0xcf, 0xce, 0xf0, 0xb4, 0xe6, 0x73,
    0x96, 0xac, 0x74, 0x22, 0xe7, 0xad, 0x35, 0x85, 0xe2, 0xf9, 0x37, 0xe8, 0x1c, 0x75, 0xdf, 0x6e,
    0x47, 0xf1, 0x1a, 0x71, 0x1d, 0x29, 0xc5, 0x89, 0x6f, 0xb7, 0x62, 0x0e, 0xaa, 0x18, 0xbe, 0x1b,
    0xfc, 0x56, 0x3e, 0x4b, 0xc6, 0xd2, 0x79, 0x20, 0x9a, 0xdb, 0xc0, 0xfe, 0x78, 0xcd, 0x5a, 0xf4,
    0x1f, 0xdd, 0xa8, 0x33, 0x88, 0x07, 0xc7, 0x31, 0xb1, 0x12, 0x10, 0x59, 0x27, 0x80, 0xec, 0x5f,
    0x60, 0x51, 0x7f, 0xa9, 0x19, 0xb5, 0x4a, 0x0d, 0x2d, 0xe5, 0x7a, 0x9f, 0x93, 0xc9, 0x9c, 0xef,
    0xa0, 0xe0, 0x3b, 0x4d, 0xae, 0x2a, 0xf5, 0xb0, 0xc8, 0xeb, 0xbb, 0x3c, 0x83, 0x53, 0x99, 0x61,
    0x17, 0x2b, 0x04, 0x7e, 0xba, 0x77, 0xd6, 0x26, 0xe1, 0x69, 0x14, 0x63, 0x55, 0x21, 0x0c, 0x7d,
]);

// FIPS 197 Round constants (1-indexed)
let rcon: Array<Int> = rt::arr_of_list([
    0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
]);

fn xtime(a: Int) -> Int {
    let shifted = rt::bit_and(rt::bit_shl(a, 1), 0xff);
    if rt::bit_and(a, 0x80) != 0 {
        rt::bit_xor(shifted, 0x1b)
    } else {
        shifted
    }
}

// Expand 16/24/32-byte AES key into (round_keys_bytes, num_rounds).
fn expand_key(key: String) -> Result<(Array<Int>, Int), String> {
    let klen = rt::str_len(key);
    if klen != 16 && klen != 24 && klen != 32 {
        Err("aes: invalid key length (expected 16, 24, or 32 bytes)")
    } else {
        let nk = klen / 4;
        let nr = nk + 6;
        let total_words = 4 * (nr + 1);
        let rk = rt::arr_make(total_words * 4, 0);

        let mut i = 0;
        while i < klen {
            rt::arr_set(rk, i, rt::str_byte_at(key, i));
            i = i + 1;
        }

        let mut w = nk;
        while w < total_words {
            let prev = (w - 1) * 4;
            let mut t0 = rt::arr_get(rk, prev);
            let mut t1 = rt::arr_get(rk, prev + 1);
            let mut t2 = rt::arr_get(rk, prev + 2);
            let mut t3 = rt::arr_get(rk, prev + 3);

            if w % nk == 0 {
                // RotWord + SubWord + Rcon
                let tmp = t0;
                t0 = rt::bit_xor(rt::arr_get(sbox, t1), rt::arr_get(rcon, w / nk));
                t1 = rt::arr_get(sbox, t2);
                t2 = rt::arr_get(sbox, t3);
                t3 = rt::arr_get(sbox, tmp);
            } else if nk > 6 && w % nk == 4 {
                // SubWord only (AES-256)
                t0 = rt::arr_get(sbox, t0);
                t1 = rt::arr_get(sbox, t1);
                t2 = rt::arr_get(sbox, t2);
                t3 = rt::arr_get(sbox, t3);
            }

            let base = (w - nk) * 4;
            let dst = w * 4;
            rt::arr_set(rk, dst, rt::bit_xor(rt::arr_get(rk, base), t0));
            rt::arr_set(rk, dst + 1, rt::bit_xor(rt::arr_get(rk, base + 1), t1));
            rt::arr_set(rk, dst + 2, rt::bit_xor(rt::arr_get(rk, base + 2), t2));
            rt::arr_set(rk, dst + 3, rt::bit_xor(rt::arr_get(rk, base + 3), t3));
            w = w + 1;
        }

        Ok((rk, nr))
    }
}

fn add_round_key(st: Array<Int>, rk: Array<Int>, round: Int) -> Unit {
    let off = round * 16;
    let mut i = 0;
    while i < 16 {
        rt::arr_set(st, i, rt::bit_xor(rt::arr_get(st, i), rt::arr_get(rk, off + i)));
        i = i + 1;
    }
}

fn sub_bytes(st: Array<Int>) -> Unit {
    let mut i = 0;
    while i < 16 {
        rt::arr_set(st, i, rt::arr_get(sbox, rt::arr_get(st, i)));
        i = i + 1;
    }
}

fn inv_sub_bytes(st: Array<Int>) -> Unit {
    let mut i = 0;
    while i < 16 {
        rt::arr_set(st, i, rt::arr_get(inv_sbox, rt::arr_get(st, i)));
        i = i + 1;
    }
}

fn shift_rows(st: Array<Int>) -> Unit {
    // Row 1: shift left by 1
    let t1 = rt::arr_get(st, 1);
    rt::arr_set(st, 1, rt::arr_get(st, 5));
    rt::arr_set(st, 5, rt::arr_get(st, 9));
    rt::arr_set(st, 9, rt::arr_get(st, 13));
    rt::arr_set(st, 13, t1);

    // Row 2: shift left by 2
    let t2a = rt::arr_get(st, 2);
    rt::arr_set(st, 2, rt::arr_get(st, 10));
    rt::arr_set(st, 10, t2a);
    let t2b = rt::arr_get(st, 6);
    rt::arr_set(st, 6, rt::arr_get(st, 14));
    rt::arr_set(st, 14, t2b);

    // Row 3: shift left by 3 (right by 1)
    let t3 = rt::arr_get(st, 15);
    rt::arr_set(st, 15, rt::arr_get(st, 11));
    rt::arr_set(st, 11, rt::arr_get(st, 7));
    rt::arr_set(st, 7, rt::arr_get(st, 3));
    rt::arr_set(st, 3, t3);
}

fn inv_shift_rows(st: Array<Int>) -> Unit {
    // Row 1: shift right by 1
    let t1 = rt::arr_get(st, 13);
    rt::arr_set(st, 13, rt::arr_get(st, 9));
    rt::arr_set(st, 9, rt::arr_get(st, 5));
    rt::arr_set(st, 5, rt::arr_get(st, 1));
    rt::arr_set(st, 1, t1);

    // Row 2: shift right by 2
    let t2a = rt::arr_get(st, 2);
    rt::arr_set(st, 2, rt::arr_get(st, 10));
    rt::arr_set(st, 10, t2a);
    let t2b = rt::arr_get(st, 6);
    rt::arr_set(st, 6, rt::arr_get(st, 14));
    rt::arr_set(st, 14, t2b);

    // Row 3: shift right by 3 (left by 1)
    let t3 = rt::arr_get(st, 3);
    rt::arr_set(st, 3, rt::arr_get(st, 7));
    rt::arr_set(st, 7, rt::arr_get(st, 11));
    rt::arr_set(st, 11, rt::arr_get(st, 15));
    rt::arr_set(st, 15, t3);
}

fn mix_columns(st: Array<Int>) -> Unit {
    let mut c = 0;
    while c < 4 {
        let i = c * 4;
        let a0 = rt::arr_get(st, i);
        let a1 = rt::arr_get(st, i + 1);
        let a2 = rt::arr_get(st, i + 2);
        let a3 = rt::arr_get(st, i + 3);

        let m2_0 = xtime(a0);
        let m2_1 = xtime(a1);
        let m2_2 = xtime(a2);
        let m2_3 = xtime(a3);

        let r0 = rt::bit_xor(rt::bit_xor(m2_0, rt::bit_xor(m2_1, a1)), rt::bit_xor(a2, a3));
        let r1 = rt::bit_xor(rt::bit_xor(a0, m2_1), rt::bit_xor(rt::bit_xor(m2_2, a2), a3));
        let r2 = rt::bit_xor(rt::bit_xor(a0, a1), rt::bit_xor(m2_2, rt::bit_xor(m2_3, a3)));
        let r3 = rt::bit_xor(rt::bit_xor(rt::bit_xor(m2_0, a0), a1), rt::bit_xor(a2, m2_3));

        rt::arr_set(st, i, r0);
        rt::arr_set(st, i + 1, r1);
        rt::arr_set(st, i + 2, r2);
        rt::arr_set(st, i + 3, r3);
        c = c + 1;
    }
}

fn inv_mix_columns(st: Array<Int>) -> Unit {
    let mut c = 0;
    while c < 4 {
        let i = c * 4;
        let a0 = rt::arr_get(st, i);
        let a1 = rt::arr_get(st, i + 1);
        let a2 = rt::arr_get(st, i + 2);
        let a3 = rt::arr_get(st, i + 3);

        let a0_2 = xtime(a0);
        let a0_4 = xtime(a0_2);
        let a0_8 = xtime(a0_4);

        let a1_2 = xtime(a1);
        let a1_4 = xtime(a1_2);
        let a1_8 = xtime(a1_4);

        let a2_2 = xtime(a2);
        let a2_4 = xtime(a2_2);
        let a2_8 = xtime(a2_4);

        let a3_2 = xtime(a3);
        let a3_4 = xtime(a3_2);
        let a3_8 = xtime(a3_4);

        let m14_0 = rt::bit_xor(rt::bit_xor(a0_8, a0_4), a0_2);
        let m11_0 = rt::bit_xor(rt::bit_xor(a0_8, a0_2), a0);
        let m13_0 = rt::bit_xor(rt::bit_xor(a0_8, a0_4), a0);
        let m9_0 = rt::bit_xor(a0_8, a0);

        let m14_1 = rt::bit_xor(rt::bit_xor(a1_8, a1_4), a1_2);
        let m11_1 = rt::bit_xor(rt::bit_xor(a1_8, a1_2), a1);
        let m13_1 = rt::bit_xor(rt::bit_xor(a1_8, a1_4), a1);
        let m9_1 = rt::bit_xor(a1_8, a1);

        let m14_2 = rt::bit_xor(rt::bit_xor(a2_8, a2_4), a2_2);
        let m11_2 = rt::bit_xor(rt::bit_xor(a2_8, a2_2), a2);
        let m13_2 = rt::bit_xor(rt::bit_xor(a2_8, a2_4), a2);
        let m9_2 = rt::bit_xor(a2_8, a2);

        let m14_3 = rt::bit_xor(rt::bit_xor(a3_8, a3_4), a3_2);
        let m11_3 = rt::bit_xor(rt::bit_xor(a3_8, a3_2), a3);
        let m13_3 = rt::bit_xor(rt::bit_xor(a3_8, a3_4), a3);
        let m9_3 = rt::bit_xor(a3_8, a3);

        rt::arr_set(st, i, rt::bit_xor(rt::bit_xor(m14_0, m11_1), rt::bit_xor(m13_2, m9_3)));
        rt::arr_set(st, i + 1, rt::bit_xor(rt::bit_xor(m9_0, m14_1), rt::bit_xor(m11_2, m13_3)));
        rt::arr_set(st, i + 2, rt::bit_xor(rt::bit_xor(m13_0, m9_1), rt::bit_xor(m14_2, m11_3)));
        rt::arr_set(st, i + 3, rt::bit_xor(rt::bit_xor(m11_0, m13_1), rt::bit_xor(m9_2, m14_3)));
        c = c + 1;
    }
}

fn encrypt_state(rk: Array<Int>, nr: Int, st: Array<Int>) -> Unit {
    add_round_key(st, rk, 0);
    let mut r = 1;
    while r < nr {
        sub_bytes(st);
        shift_rows(st);
        mix_columns(st);
        add_round_key(st, rk, r);
        r = r + 1;
    }
    sub_bytes(st);
    shift_rows(st);
    add_round_key(st, rk, nr);
}

fn decrypt_state(rk: Array<Int>, nr: Int, st: Array<Int>) -> Unit {
    add_round_key(st, rk, nr);
    let mut r = nr - 1;
    while r >= 1 {
        inv_shift_rows(st);
        inv_sub_bytes(st);
        add_round_key(st, rk, r);
        inv_mix_columns(st);
        r = r - 1;
    }
    inv_shift_rows(st);
    inv_sub_bytes(st);
    add_round_key(st, rk, 0);
}

fn state_to_string(st: Array<Int>) -> String {
    let buf = rt::buf_new(16);
    let mut i = 0;
    while i < 16 {
        rt::buf_push_byte(buf, rt::arr_get(st, i));
        i = i + 1;
    }
    rt::buf_contents(buf)
}

fn string_to_state(block: String) -> Array<Int> {
    let st = rt::arr_make(16, 0);
    let mut i = 0;
    while i < 16 {
        rt::arr_set(st, i, rt::str_byte_at(block, i));
        i = i + 1;
    }
    st
}

fn copy_state(src: Array<Int>) -> Array<Int> {
    let dst = rt::arr_make(16, 0);
    let mut i = 0;
    while i < 16 {
        rt::arr_set(dst, i, rt::arr_get(src, i));
        i = i + 1;
    }
    dst
}

/// FIPS 197 AES single-block encryption (16/24/32-byte key, 16-byte block).
pub fn encrypt_block(key: String, block: String) -> Result<String, String> {
    if rt::str_len(block) != 16 {
        Err("aes::encrypt_block: block must be 16 bytes")
    } else {
        match expand_key(key) {
            Err(e) => Err(e),
            Ok((rk, nr)) => {
                let st = string_to_state(block);
                encrypt_state(rk, nr, st);
                Ok(state_to_string(st))
            },
        }
    }
}

/// FIPS 197 AES single-block decryption (16/24/32-byte key, 16-byte block).
pub fn decrypt_block(key: String, block: String) -> Result<String, String> {
    if rt::str_len(block) != 16 {
        Err("aes::decrypt_block: block must be 16 bytes")
    } else {
        match expand_key(key) {
            Err(e) => Err(e),
            Ok((rk, nr)) => {
                let st = string_to_state(block);
                decrypt_state(rk, nr, st);
                Ok(state_to_string(st))
            },
        }
    }
}

/// AES-CTR stream cipher (Go `crypto/cipher.NewCTR` — 16-byte big-endian counter increment).
pub fn ctr_xor(key: String, iv16: String, data: String) -> Result<String, String> {
    if rt::str_len(iv16) != 16 {
        Err("aes::ctr_xor: IV must be 16 bytes")
    } else {
        match expand_key(key) {
            Err(e) => Err(e),
            Ok((rk, nr)) => {
                let ctr = string_to_state(iv16);
                let data_len = rt::str_len(data);
                let out = rt::buf_new(data_len);
                let mut off = 0;
                while off < data_len {
                    let ks = copy_state(ctr);
                    encrypt_state(rk, nr, ks);
                    let rem = data_len - off;
                    let chunk = if rem < 16 { rem } else { 16 };
                    let mut i = 0;
                    while i < chunk {
                        let b = rt::bit_xor(rt::str_byte_at(data, off + i), rt::arr_get(ks, i));
                        rt::buf_push_byte(out, b);
                        i = i + 1;
                    }
                    // Increment full 128-bit big-endian counter
                    let mut j = 15;
                    let mut carry = 1;
                    while j >= 0 && carry > 0 {
                        let sum = rt::arr_get(ctr, j) + carry;
                        rt::arr_set(ctr, j, rt::bit_and(sum, 0xff));
                        carry = rt::bit_shr(sum, 8);
                        j = j - 1;
                    }
                    off = off + chunk;
                }
                Ok(rt::buf_contents(out))
            },
        }
    }
}

// ======================================================================
// NIST SP 800-38D AES-GCM (GHASH over GF(2^128) + GCTR with 32-bit inc)
// ======================================================================

// GF(2^128) multiplication per NIST SP 800-38D Algorithm 1.
// Polynomial: x^128 + x^7 + x^2 + x + 1 (R = 0xE1000000_00000000 in high word).
fn ghash_mul(x_hi: UInt64, x_lo: UInt64, h_hi: UInt64, h_lo: UInt64) -> (UInt64, UInt64) {
    let mut z_hi: UInt64 = 0u64;
    let mut z_lo: UInt64 = 0u64;
    let mut v_hi: UInt64 = h_hi;
    let mut v_lo: UInt64 = h_lo;
    let r_poly: UInt64 = 0xe100000000000000u64;

    let mut i = 0;
    while i < 128 {
        let bit_set =
            if i < 64 {
                rt::u64_and(rt::u64_shr(x_hi, 63 - i), 1u64) != 0u64
            } else {
                rt::u64_and(rt::u64_shr(x_lo, 127 - i), 1u64) != 0u64
            };
        if bit_set {
            z_hi = rt::u64_xor(z_hi, v_hi);
            z_lo = rt::u64_xor(z_lo, v_lo);
        }
        let lsb = rt::u64_and(v_lo, 1u64) != 0u64;
        let carry = rt::u64_shl(rt::u64_and(v_hi, 1u64), 63);
        v_lo = rt::u64_or(rt::u64_shr(v_lo, 1), carry);
        v_hi = rt::u64_shr(v_hi, 1);
        if lsb {
            v_hi = rt::u64_xor(v_hi, r_poly);
        }
        i = i + 1;
    };
    (z_hi, z_lo)
}

fn read_u64_be_padded(data: String, off: Int, total_len: Int) -> UInt64 {
    let mut acc: UInt64 = 0u64;
    let mut i = 0;
    while i < 8 {
        let idx = off + i;
        let b = if idx < total_len { rt::str_byte_at(data, idx) } else { 0 };
        acc = rt::u64_or(rt::u64_shl(acc, 8), rt::u64_of_int(b));
        i = i + 1;
    }
    acc
}

fn state_to_u64_pair(st: Array<Int>) -> (UInt64, UInt64) {
    let mut hi: UInt64 = 0u64;
    let mut lo: UInt64 = 0u64;
    let mut i = 0;
    while i < 8 {
        hi = rt::u64_or(rt::u64_shl(hi, 8), rt::u64_of_int(rt::arr_get(st, i)));
        lo = rt::u64_or(rt::u64_shl(lo, 8), rt::u64_of_int(rt::arr_get(st, i + 8)));
        i = i + 1;
    };
    (hi, lo)
}

fn ghash_update_bytes(y_hi: UInt64, y_lo: UInt64, h_hi: UInt64, h_lo: UInt64, data: String) -> (UInt64, UInt64) {
    let n = rt::str_len(data);
    let mut cur_hi: UInt64 = y_hi;
    let mut cur_lo: UInt64 = y_lo;
    let mut off = 0;
    while off < n {
        let b_hi = read_u64_be_padded(data, off, n);
        let b_lo = read_u64_be_padded(data, off + 8, n);
        let (nh, nl) = ghash_mul(rt::u64_xor(cur_hi, b_hi), rt::u64_xor(cur_lo, b_lo), h_hi, h_lo);
        cur_hi = nh;
        cur_lo = nl;
        off = off + 16;
    };
    (cur_hi, cur_lo)
}

fn gcm_make_j0(nonce12: String) -> Array<Int> {
    let j0 = rt::arr_make(16, 0);
    let mut i = 0;
    while i < 12 {
        rt::arr_set(j0, i, rt::str_byte_at(nonce12, i));
        i = i + 1;
    }
    rt::arr_set(j0, 15, 1);
    j0
}

fn gcm_inc32(ctr: Array<Int>) -> Unit {
    let mut j = 15;
    let mut carry = 1;
    while j >= 12 && carry > 0 {
        let sum = rt::arr_get(ctr, j) + carry;
        rt::arr_set(ctr, j, rt::bit_and(sum, 0xff));
        carry = rt::bit_shr(sum, 8);
        j = j - 1;
    }
}

fn gcm_gctr(rk: Array<Int>, nr: Int, j0: Array<Int>, data: String) -> String {
    let ctr = copy_state(j0);
    gcm_inc32(ctr);
    let data_len = rt::str_len(data);
    let out = rt::buf_new(data_len);
    let mut off = 0;
    while off < data_len {
        let ks = copy_state(ctr);
        encrypt_state(rk, nr, ks);
        let rem = data_len - off;
        let chunk = if rem < 16 { rem } else { 16 };
        let mut i = 0;
        while i < chunk {
            let b = rt::bit_xor(rt::str_byte_at(data, off + i), rt::arr_get(ks, i));
            rt::buf_push_byte(out, b);
            i = i + 1;
        }
        gcm_inc32(ctr);
        off = off + chunk;
    }
    rt::buf_contents(out)
}

fn gcm_compute_tag(rk: Array<Int>, nr: Int, j0: Array<Int>, aad: String, ct: String) -> String {
    // H = AES_K(0^128)
    let h_st = rt::arr_make(16, 0);
    encrypt_state(rk, nr, h_st);
    let (h_hi, h_lo) = state_to_u64_pair(h_st);

    // GHASH(H, AAD, CT)
    let (y1_hi, y1_lo) = ghash_update_bytes(0u64, 0u64, h_hi, h_lo, aad);
    let (y2_hi, y2_lo) = ghash_update_bytes(y1_hi, y1_lo, h_hi, h_lo, ct);

    let aad_bits: UInt64 = rt::u64_of_int(rt::str_len(aad)) * 8u64;
    let ct_bits: UInt64 = rt::u64_of_int(rt::str_len(ct)) * 8u64;
    let (s_hi, s_lo) = ghash_mul(rt::u64_xor(y2_hi, aad_bits), rt::u64_xor(y2_lo, ct_bits), h_hi, h_lo);

    // Tag = S XOR AES_K(J0)
    let mask_st = copy_state(j0);
    encrypt_state(rk, nr, mask_st);
    let (m_hi, m_lo) = state_to_u64_pair(mask_st);

    bytes::put_u64_be(rt::u64_xor(s_hi, m_hi)) ++ bytes::put_u64_be(rt::u64_xor(s_lo, m_lo))
}

/// NIST SP 800-38D AES-GCM authenticated encryption (12-byte nonce, returns ciphertext || 16-byte tag).
pub fn gcm_seal(key: String, nonce12: String, aad: String, plaintext: String) -> Result<String, String> {
    if rt::str_len(nonce12) != 12 {
        Err("aes::gcm_seal: nonce must be 12 bytes")
    } else {
        match expand_key(key) {
            Err(e) => Err(e),
            Ok((rk, nr)) => {
                let j0 = gcm_make_j0(nonce12);
                let ct = gcm_gctr(rk, nr, j0, plaintext);
                let tag = gcm_compute_tag(rk, nr, j0, aad, ct);
                Ok(ct ++ tag)
            },
        }
    }
}

/// NIST SP 800-38D AES-GCM authenticated decryption (12-byte nonce, constant-time tag verification).
pub fn gcm_open(key: String, nonce12: String, aad: String, ciphertext_and_tag: String) -> Result<String, String> {
    if rt::str_len(nonce12) != 12 {
        Err("aes::gcm_open: nonce must be 12 bytes")
    } else {
        let total = rt::str_len(ciphertext_and_tag);
        if total < 16 {
            Err("aes::gcm_open: ciphertext too short (missing 16-byte tag)")
        } else {
            match expand_key(key) {
                Err(e) => Err(e),
                Ok((rk, nr)) => {
                    let ct_len = total - 16;
                    let ct = rt::str_sub(ciphertext_and_tag, 0, ct_len);
                    let tag = rt::str_sub(ciphertext_and_tag, ct_len, 16);
                    let j0 = gcm_make_j0(nonce12);
                    let expected_tag = gcm_compute_tag(rk, nr, j0, aad, ct);
                    if !crypto::constant_time_eq(tag, expected_tag) {
                        Err("aes::gcm_open: authentication failed")
                    } else {
                        Ok(gcm_gctr(rk, nr, j0, ct))
                    }
                },
            }
        }
    }
}
