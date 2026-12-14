// std::chacha — RFC 8439 ChaCha20, Poly1305, ChaCha20-Poly1305 AEAD,
// RFC 5869 HKDF-SHA256, and RFC 2898 / RFC 6070 PBKDF2-HMAC-SHA256 in pure XCaml.
// Translated from Go `golang.org/x/crypto/chacha20poly1305`, `crypto/hkdf`, and `crypto/pbkdf2`.

use std::bytes;
use std::collections::numarray;
use std::core::option;
use std::crypto;

// ======================================================================
// RFC 8439 ChaCha20 Stream Cipher
// ======================================================================

fn get_u32_le_unchecked(s: String, off: Int) -> UInt32 {
    bytes::get_u32_le(s, off).unwrap_or(0u32)
}

fn chacha_quarter_round(w: numarray::U32Array, a: Int, b: Int, c: Int, d: Int) -> Unit {
    let mut va = numarray::u32_get_unchecked(w, a);
    let mut vb = numarray::u32_get_unchecked(w, b);
    let mut vc = numarray::u32_get_unchecked(w, c);
    let mut vd = numarray::u32_get_unchecked(w, d);

    va = va + vb;
    vd = rt::u32_rotl(rt::u32_xor(vd, va), 16);

    vc = vc + vd;
    vb = rt::u32_rotl(rt::u32_xor(vb, vc), 12);

    va = va + vb;
    vd = rt::u32_rotl(rt::u32_xor(vd, va), 8);

    vc = vc + vd;
    vb = rt::u32_rotl(rt::u32_xor(vb, vc), 7);

    numarray::u32_set_unchecked(w, a, va);
    numarray::u32_set_unchecked(w, b, vb);
    numarray::u32_set_unchecked(w, c, vc);
    numarray::u32_set_unchecked(w, d, vd);
}

fn chacha20_block_raw(key32: String, counter: UInt32, nonce12: String) -> String {
    let state = numarray::u32_make(16, 0u32);
    // "expand 32-byte k"
    numarray::u32_set_unchecked(state, 0, 0x61707865u32);
    numarray::u32_set_unchecked(state, 1, 0x3320646eu32);
    numarray::u32_set_unchecked(state, 2, 0x79622d32u32);
    numarray::u32_set_unchecked(state, 3, 0x6b206574u32);

    let mut i = 0;
    while i < 8 {
        numarray::u32_set_unchecked(state, 4 + i, get_u32_le_unchecked(key32, i * 4));
        i = i + 1;
    }

    numarray::u32_set_unchecked(state, 12, counter);
    numarray::u32_set_unchecked(state, 13, get_u32_le_unchecked(nonce12, 0));
    numarray::u32_set_unchecked(state, 14, get_u32_le_unchecked(nonce12, 4));
    numarray::u32_set_unchecked(state, 15, get_u32_le_unchecked(nonce12, 8));

    let w = numarray::u32_make(16, 0u32);
    let mut k = 0;
    while k < 16 {
        numarray::u32_set_unchecked(w, k, numarray::u32_get_unchecked(state, k));
        k = k + 1;
    }

    // 10 double rounds (20 rounds total)
    let mut r = 0;
    while r < 10 {
        // Column rounds
        chacha_quarter_round(w, 0, 4, 8, 12);
        chacha_quarter_round(w, 1, 5, 9, 13);
        chacha_quarter_round(w, 2, 6, 10, 14);
        chacha_quarter_round(w, 3, 7, 11, 15);
        // Diagonal rounds
        chacha_quarter_round(w, 0, 5, 10, 15);
        chacha_quarter_round(w, 1, 6, 11, 12);
        chacha_quarter_round(w, 2, 7, 8, 13);
        chacha_quarter_round(w, 3, 4, 9, 14);
        r = r + 1;
    }

    let out = rt::buf_new(64);
    let mut j = 0;
    while j < 16 {
        let wj = numarray::u32_get_unchecked(w, j);
        let sj = numarray::u32_get_unchecked(state, j);
        rt::buf_push_str(out, bytes::put_u32_le(wj + sj));
        j = j + 1;
    }
    rt::buf_contents(out)
}

/// RFC 8439 Section 2.3 ChaCha20 block function (32-byte key, 32-bit counter, 12-byte nonce -> 64-byte block).
pub fn chacha20_block(key32: String, counter: UInt32, nonce12: String) -> Result<String, String> {
    if rt::str_len(key32) != 32 {
        Err("chacha::chacha20_block: key must be 32 bytes")
    } else if rt::str_len(nonce12) != 12 {
        Err("chacha::chacha20_block: nonce must be 12 bytes")
    } else {
        Ok(chacha20_block_raw(key32, counter, nonce12))
    }
}

fn chacha20_xor_raw(key32: String, counter: UInt32, nonce12: String, data: String) -> String {
    let data_len = rt::str_len(data);
    let out = rt::buf_new(data_len);
    let mut ctr = counter;
    let mut off = 0;
    while off < data_len {
        let ks = chacha20_block_raw(key32, ctr, nonce12);
        let rem = data_len - off;
        let chunk = if rem < 64 { rem } else { 64 };
        let mut i = 0;
        while i < chunk {
            let b = rt::bit_xor(rt::str_byte_at(data, off + i), rt::str_byte_at(ks, i));
            rt::buf_push_byte(out, b);
            i = i + 1;
        }
        ctr = ctr + 1u32;
        off = off + chunk;
    }
    rt::buf_contents(out)
}

/// RFC 8439 Section 2.4 ChaCha20 stream cipher XOR.
pub fn chacha20_xor(key32: String, counter: UInt32, nonce12: String, data: String) -> Result<String, String> {
    if rt::str_len(key32) != 32 {
        Err("chacha::chacha20_xor: key must be 32 bytes")
    } else if rt::str_len(nonce12) != 12 {
        Err("chacha::chacha20_xor: nonce must be 12 bytes")
    } else {
        Ok(chacha20_xor_raw(key32, counter, nonce12, data))
    }
}

// ======================================================================
// RFC 8439 Poly1305 One-Time Authenticator (5 x 26-bit limbs mod 2^130 - 5)
// ======================================================================

fn read_u32_le_int(s: String, off: Int) -> Int {
    let b0 = rt::str_byte_at(s, off);
    let b1 = rt::str_byte_at(s, off + 1);
    let b2 = rt::str_byte_at(s, off + 2);
    let b3 = rt::str_byte_at(s, off + 3);
    rt::bit_or(
        rt::bit_or(b0, rt::bit_shl(b1, 8)),
        rt::bit_or(rt::bit_shl(b2, 16), rt::bit_shl(b3, 24))
    )
}

fn read_arr_u32_le(arr: Array<Int>, off: Int) -> Int {
    let b0 = rt::arr_get(arr, off);
    let b1 = rt::arr_get(arr, off + 1);
    let b2 = rt::arr_get(arr, off + 2);
    let b3 = rt::arr_get(arr, off + 3);
    rt::bit_or(
        rt::bit_or(b0, rt::bit_shl(b1, 8)),
        rt::bit_or(rt::bit_shl(b2, 16), rt::bit_shl(b3, 24))
    )
}

fn push_u32_le_int(buf: rt::Buffer, v: Int) -> Unit {
    rt::buf_push_byte(buf, rt::bit_and(v, 0xff));
    rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(v, 8), 0xff));
    rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(v, 16), 0xff));
    rt::buf_push_byte(buf, rt::bit_and(rt::bit_shr(v, 24), 0xff));
}

fn poly1305_raw(key32: String, msg: String) -> String {
    let mask26 = 0x3ffffff;

    // Clamped r = key[0..16]
    let t0 = rt::bit_and(read_u32_le_int(key32, 0), 0x0fffffff);
    let t1 = rt::bit_and(read_u32_le_int(key32, 4), 0x0ffffffc);
    let t2 = rt::bit_and(read_u32_le_int(key32, 8), 0x0ffffffc);
    let t3 = rt::bit_and(read_u32_le_int(key32, 12), 0x0ffffffc);

    // Split r into 5 x 26-bit limbs
    let r0 = rt::bit_and(t0, mask26);
    let r1 = rt::bit_and(rt::bit_or(rt::bit_shr(t0, 26), rt::bit_shl(t1, 6)), mask26);
    let r2 = rt::bit_and(rt::bit_or(rt::bit_shr(t1, 20), rt::bit_shl(t2, 12)), mask26);
    let r3 = rt::bit_and(rt::bit_or(rt::bit_shr(t2, 14), rt::bit_shl(t3, 18)), mask26);
    let r4 = rt::bit_shr(t3, 8);

    // Precompute 5 * r_i for mod 2^130 - 5 reduction
    let s1 = r1 * 5;
    let s2 = r2 * 5;
    let s3 = r3 * 5;
    let s4 = r4 * 5;

    // Accumulator h = 0
    let mut h0 = 0;
    let mut h1 = 0;
    let mut h2 = 0;
    let mut h3 = 0;
    let mut h4 = 0;

    let msg_len = rt::str_len(msg);
    let blk = rt::arr_make(17, 0);
    let mut off = 0;
    while off < msg_len {
        let rem = msg_len - off;
        let chunk = if rem < 16 { rem } else { 16 };
        let mut i = 0;
        while i < 17 {
            rt::arr_set(blk, i, 0);
            i = i + 1;
        }
        let mut j = 0;
        while j < chunk {
            rt::arr_set(blk, j, rt::str_byte_at(msg, off + j));
            j = j + 1;
        }
        // Append 0x01 byte immediately after the chunk (high bit 2^(8*chunk))
        rt::arr_set(blk, chunk, 1);

        let m0 = read_arr_u32_le(blk, 0);
        let m1 = read_arr_u32_le(blk, 4);
        let m2 = read_arr_u32_le(blk, 8);
        let m3 = read_arr_u32_le(blk, 12);
        let m4 = rt::arr_get(blk, 16);

        // h += block
        h0 = h0 + rt::bit_and(m0, mask26);
        h1 = h1 + rt::bit_and(rt::bit_or(rt::bit_shr(m0, 26), rt::bit_shl(m1, 6)), mask26);
        h2 = h2 + rt::bit_and(rt::bit_or(rt::bit_shr(m1, 20), rt::bit_shl(m2, 12)), mask26);
        h3 = h3 + rt::bit_and(rt::bit_or(rt::bit_shr(m2, 14), rt::bit_shl(m3, 18)), mask26);
        h4 = h4 + rt::bit_or(rt::bit_shr(m3, 8), rt::bit_shl(m4, 24));

        // h *= r (mod 2^130 - 5)
        let d0 = h0 * r0 + h1 * s4 + h2 * s3 + h3 * s2 + h4 * s1;
        let mut d1 = h0 * r1 + h1 * r0 + h2 * s4 + h3 * s3 + h4 * s2;
        let mut d2 = h0 * r2 + h1 * r1 + h2 * r0 + h3 * s4 + h4 * s3;
        let mut d3 = h0 * r3 + h1 * r2 + h2 * r1 + h3 * r0 + h4 * s4;
        let mut d4 = h0 * r4 + h1 * r3 + h2 * r2 + h3 * r1 + h4 * r0;

        // Partial carry propagation
        let mut c = rt::bit_shr(d0, 26);
        h0 = rt::bit_and(d0, mask26);
        d1 = d1 + c;

        c = rt::bit_shr(d1, 26);
        h1 = rt::bit_and(d1, mask26);
        d2 = d2 + c;

        c = rt::bit_shr(d2, 26);
        h2 = rt::bit_and(d2, mask26);
        d3 = d3 + c;

        c = rt::bit_shr(d3, 26);
        h3 = rt::bit_and(d3, mask26);
        d4 = d4 + c;

        c = rt::bit_shr(d4, 26);
        h4 = rt::bit_and(d4, mask26);
        h0 = h0 + c * 5;

        c = rt::bit_shr(h0, 26);
        h0 = rt::bit_and(h0, mask26);
        h1 = h1 + c;

        off = off + chunk;
    }

    // Final carry propagation
    let mut c = rt::bit_shr(h1, 26);
    h1 = rt::bit_and(h1, mask26);
    h2 = h2 + c;

    c = rt::bit_shr(h2, 26);
    h2 = rt::bit_and(h2, mask26);
    h3 = h3 + c;

    c = rt::bit_shr(h3, 26);
    h3 = rt::bit_and(h3, mask26);
    h4 = h4 + c;

    c = rt::bit_shr(h4, 26);
    h4 = rt::bit_and(h4, mask26);
    h0 = h0 + c * 5;

    c = rt::bit_shr(h0, 26);
    h0 = rt::bit_and(h0, mask26);
    h1 = h1 + c;

    // Constant-time conditional subtraction of p = 2^130 - 5:
    // Compute g = h + 5 - 2^130; if g >= 0 then select g else keep h.
    let mut g0 = h0 + 5;
    c = rt::bit_shr(g0, 26);
    g0 = rt::bit_and(g0, mask26);

    let mut g1 = h1 + c;
    c = rt::bit_shr(g1, 26);
    g1 = rt::bit_and(g1, mask26);

    let mut g2 = h2 + c;
    c = rt::bit_shr(g2, 26);
    g2 = rt::bit_and(g2, mask26);

    let mut g3 = h3 + c;
    c = rt::bit_shr(g3, 26);
    g3 = rt::bit_and(g3, mask26);

    let g4 = h4 + c - rt::bit_shl(1, 26);

    let sel = if g4 >= 0 { -1 } else { 0 };
    let nsel = rt::bit_not(sel);
    h0 = rt::bit_or(rt::bit_and(g0, sel), rt::bit_and(h0, nsel));
    h1 = rt::bit_or(rt::bit_and(g1, sel), rt::bit_and(h1, nsel));
    h2 = rt::bit_or(rt::bit_and(g2, sel), rt::bit_and(h2, nsel));
    h3 = rt::bit_or(rt::bit_and(g3, sel), rt::bit_and(h3, nsel));
    h4 = rt::bit_or(rt::bit_and(g4, sel), rt::bit_and(h4, nsel));

    // Reassemble h mod 2^128 into 4 x 32-bit little-endian words
    let mask32 = 0xffffffff;
    let w0 = rt::bit_and(rt::bit_or(h0, rt::bit_shl(h1, 26)), mask32);
    let w1 = rt::bit_and(rt::bit_or(rt::bit_shr(h1, 6), rt::bit_shl(h2, 20)), mask32);
    let w2 = rt::bit_and(rt::bit_or(rt::bit_shr(h2, 12), rt::bit_shl(h3, 14)), mask32);
    let w3 = rt::bit_and(rt::bit_or(rt::bit_shr(h3, 18), rt::bit_shl(h4, 8)), mask32);

    // Add pad s = key[16..32] mod 2^128
    let f0 = w0 + read_u32_le_int(key32, 16);
    let f1 = w1 + read_u32_le_int(key32, 20) + rt::bit_shr(f0, 32);
    let f2 = w2 + read_u32_le_int(key32, 24) + rt::bit_shr(f1, 32);
    let f3 = w3 + read_u32_le_int(key32, 28) + rt::bit_shr(f2, 32);

    let out = rt::buf_new(16);
    push_u32_le_int(out, f0);
    push_u32_le_int(out, f1);
    push_u32_le_int(out, f2);
    push_u32_le_int(out, f3);
    rt::buf_contents(out)
}

/// RFC 8439 Section 2.5 Poly1305 one-time MAC (32-byte key -> 16-byte tag).
pub fn poly1305(key32: String, msg: String) -> Result<String, String> {
    if rt::str_len(key32) != 32 {
        Err("chacha::poly1305: key must be 32 bytes")
    } else {
        Ok(poly1305_raw(key32, msg))
    }
}

// ======================================================================
// RFC 8439 Section 2.8 ChaCha20-Poly1305 AEAD
// ======================================================================

fn aead_compute_tag(key32: String, nonce12: String, aad: String, ct: String) -> String {
    let otk = rt::str_sub(chacha20_block_raw(key32, 0u32, nonce12), 0, 32);
    let aad_len = rt::str_len(aad);
    let ct_len = rt::str_len(ct);
    let aad_pad = (16 - (aad_len % 16)) % 16;
    let ct_pad = (16 - (ct_len % 16)) % 16;

    let mac_buf = rt::buf_new(aad_len + aad_pad + ct_len + ct_pad + 16);
    rt::buf_push_str(mac_buf, aad);
    let mut i = 0;
    while i < aad_pad {
        rt::buf_push_byte(mac_buf, 0);
        i = i + 1;
    }
    rt::buf_push_str(mac_buf, ct);
    let mut j = 0;
    while j < ct_pad {
        rt::buf_push_byte(mac_buf, 0);
        j = j + 1;
    }
    rt::buf_push_str(mac_buf, bytes::put_u64_le(rt::u64_of_int(aad_len)));
    rt::buf_push_str(mac_buf, bytes::put_u64_le(rt::u64_of_int(ct_len)));

    poly1305_raw(otk, rt::buf_contents(mac_buf))
}

/// RFC 8439 ChaCha20-Poly1305 AEAD seal (32-byte key, 12-byte nonce -> ciphertext || 16-byte tag).
pub fn aead_seal(key32: String, nonce12: String, aad: String, plaintext: String) -> Result<String, String> {
    if rt::str_len(key32) != 32 {
        Err("chacha::aead_seal: key must be 32 bytes")
    } else if rt::str_len(nonce12) != 12 {
        Err("chacha::aead_seal: nonce must be 12 bytes")
    } else {
        let ct = chacha20_xor_raw(key32, 1u32, nonce12, plaintext);
        let tag = aead_compute_tag(key32, nonce12, aad, ct);
        Ok(ct ++ tag)
    }
}

/// RFC 8439 ChaCha20-Poly1305 AEAD open (32-byte key, 12-byte nonce, constant-time tag check).
pub fn aead_open(key32: String, nonce12: String, aad: String, ciphertext_and_tag: String) -> Result<String, String> {
    if rt::str_len(key32) != 32 {
        Err("chacha::aead_open: key must be 32 bytes")
    } else if rt::str_len(nonce12) != 12 {
        Err("chacha::aead_open: nonce must be 12 bytes")
    } else {
        let total = rt::str_len(ciphertext_and_tag);
        if total < 16 {
            Err("chacha::aead_open: ciphertext too short (missing 16-byte tag)")
        } else {
            let ct_len = total - 16;
            let ct = rt::str_sub(ciphertext_and_tag, 0, ct_len);
            let tag = rt::str_sub(ciphertext_and_tag, ct_len, 16);
            let expected_tag = aead_compute_tag(key32, nonce12, aad, ct);
            if !crypto::constant_time_eq(tag, expected_tag) {
                Err("chacha::aead_open: authentication failed")
            } else {
                Ok(chacha20_xor_raw(key32, 1u32, nonce12, ct))
            }
        }
    }
}

// ======================================================================
// Key Derivation Functions: RFC 5869 HKDF-SHA256 & RFC 2898 PBKDF2-HMAC-SHA256
// ======================================================================

/// RFC 5869 HKDF-SHA256 (Extract + Expand, Go `crypto/hkdf.Key`).
pub fn hkdf_sha256(salt: String, ikm: String, info: String, length: Int) -> Result<String, String> {
    if length < 0 || length > 255 * 32 {
        Err("chacha::hkdf_sha256: length must be between 0 and 8160 bytes")
    } else if length == 0 {
        Ok("")
    } else {
        // Extract: PRK = HMAC-SHA256(salt, IKM)
        let actual_salt =
            if rt::str_len(salt) == 0 {
                bytes::repeat_byte(0, 32)
            } else {
                salt
            };
        let prk = crypto::hmac_sha256_bytes(actual_salt, ikm);

        // Expand: T(1) || T(2) || ... || T(N)
        let n = (length + 31) / 32;
        let out = rt::buf_new(n * 32);
        let mut prev = "";
        let mut i = 1;
        while i <= n {
            prev = crypto::hmac_sha256_bytes(prk, prev ++ info ++ rt::str_from_byte(i));
            rt::buf_push_str(out, prev);
            i = i + 1;
        }
        Ok(rt::str_sub(rt::buf_contents(out), 0, length))
    }
}

/// RFC 2898 / RFC 6070 PBKDF2-HMAC-SHA256 (Go `crypto/pbkdf2.Key`).
pub fn pbkdf2_hmac_sha256(password: String, salt: String, iterations: Int, key_len: Int) -> Result<String, String> {
    if iterations < 1 {
        Err("chacha::pbkdf2_hmac_sha256: iterations must be >= 1")
    } else if key_len < 0 {
        Err("chacha::pbkdf2_hmac_sha256: key_len must be >= 0")
    } else if key_len == 0 {
        Ok("")
    } else {
        let num_blocks = (key_len + 31) / 32;
        let out = rt::buf_new(num_blocks * 32);
        let acc = rt::arr_make(32, 0);
        let mut block_idx = 1;
        while block_idx <= num_blocks {
            let mut u = crypto::hmac_sha256_bytes(
                password,
                salt ++ bytes::put_u32_be(rt::u32_of_int(block_idx))
            );
            let mut j = 0;
            while j < 32 {
                rt::arr_set(acc, j, rt::str_byte_at(u, j));
                j = j + 1;
            }
            let mut iter = 2;
            while iter <= iterations {
                u = crypto::hmac_sha256_bytes(password, u);
                let mut k = 0;
                while k < 32 {
                    rt::arr_set(acc, k, rt::bit_xor(rt::arr_get(acc, k), rt::str_byte_at(u, k)));
                    k = k + 1;
                }
                iter = iter + 1;
            }
            let mut m = 0;
            while m < 32 {
                rt::buf_push_byte(out, rt::arr_get(acc, m));
                m = m + 1;
            }
            block_idx = block_idx + 1;
        }
        Ok(rt::str_sub(rt::buf_contents(out), 0, key_len))
    }
}
