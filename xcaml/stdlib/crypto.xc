// std::crypto — Cryptography in pure XCaml
// Translated from Go `crypto/sha256`, `crypto/hmac`, `crypto/subtle`, and `crypto/rand`.

use std::bytes;
use std::encoding;

fn sha256_k() -> Array<UInt32> {
    rt::arr_of_list([
        0x428a2f98u32, 0x71374491u32, 0xb5c0fbcfu32, 0xe9b5dba5u32,
        0x3956c25bu32, 0x59f111f1u32, 0x923f82a4u32, 0xab1c5ed5u32,
        0xd807aa98u32, 0x12835b01u32, 0x243185beu32, 0x550c7dc3u32,
        0x72be5d74u32, 0x80deb1feu32, 0x9bdc06a7u32, 0xc19bf174u32,
        0xe49b69c1u32, 0xefbe4786u32, 0x0fc19dc6u32, 0x240ca1ccu32,
        0x2de92c6fu32, 0x4a7484aau32, 0x5cb0a9dcu32, 0x76f988dau32,
        0x983e5152u32, 0xa831c66du32, 0xb00327c8u32, 0xbf597fc7u32,
        0xc6e00bf3u32, 0xd5a79147u32, 0x06ca6351u32, 0x14292967u32,
        0x27b70a85u32, 0x2e1b2138u32, 0x4d2c6dfcu32, 0x53380d13u32,
        0x650a7354u32, 0x766a0abbu32, 0x81c2c92eu32, 0x92722c85u32,
        0xa2bfe8a1u32, 0xa81a664bu32, 0xc24b8b70u32, 0xc76c51a3u32,
        0xd192e819u32, 0xd6990624u32, 0xf40e3585u32, 0x106aa070u32,
        0x19a4c116u32, 0x1e376c08u32, 0x2748774cu32, 0x34b0bcb5u32,
        0x391c0cb3u32, 0x4ed8aa4au32, 0x5b9cca4fu32, 0x682e6ff3u32,
        0x748f82eeu32, 0x78a5636fu32, 0x84c87814u32, 0x8cc70208u32,
        0x90befffau32, 0xa4506cebu32, 0xbef9a3f7u32, 0xc67178f2u32,
    ])
}

/// FIPS 180-4 SHA-256 returning the raw 32-byte digest (Go `crypto/sha256.Sum256`).
pub fn sha256_bytes(msg: String) -> String {
    let k = sha256_k();
    let msg_len = rt::str_len(msg);
    let bit_len = rt::u64_of_int(msg_len) * 8u64;

    // Pad message: msg || 0x80 || 0x00... || 64-bit big-endian bit length
    let rem = (msg_len + 1) % 64;
    let pad_zeros = if rem <= 56 { 56 - rem } else { 120 - rem };
    let buf = rt::buf_new(msg_len + 1 + pad_zeros + 8);
    rt::buf_push_str(buf, msg);
    rt::buf_push_byte(buf, 0x80);
    let mut z = 0;
    while z < pad_zeros {
        rt::buf_push_byte(buf, 0);
        z = z + 1;
    }
    rt::buf_push_str(buf, bytes::put_u64_be(bit_len));
    let padded = rt::buf_contents(buf);
    let total_len = rt::str_len(padded);

    // Initial hash values (first 32 bits of fractional parts of square roots of first 8 primes)
    let mut h0: UInt32 = 0x6a09e667u32;
    let mut h1: UInt32 = 0xbb67ae85u32;
    let mut h2: UInt32 = 0x3c6ef372u32;
    let mut h3: UInt32 = 0xa54ff53au32;
    let mut h4: UInt32 = 0x510e527fu32;
    let mut h5: UInt32 = 0x9b05688cu32;
    let mut h6: UInt32 = 0x1f83d9abu32;
    let mut h7: UInt32 = 0x5be0cd19u32;

    let w = rt::arr_make(64, 0u32);
    let mut off = 0;
    while off < total_len {
        let mut i = 0;
        while i < 16 {
            let word = match bytes::get_u32_be(padded, off + i * 4) {
                Some(v) => v,
                None => 0u32,
            };
            rt::arr_set(w, i, word);
            i = i + 1;
        }
        while i < 64 {
            let w15: UInt32 = rt::arr_get(w, i - 15);
            let w2: UInt32 = rt::arr_get(w, i - 2);
            let w16: UInt32 = rt::arr_get(w, i - 16);
            let w7: UInt32 = rt::arr_get(w, i - 7);
            let s0: UInt32 = rt::u32_xor(rt::u32_xor(rt::u32_rotr(w15, 7), rt::u32_rotr(w15, 18)), rt::u32_shr(w15, 3));
            let s1: UInt32 = rt::u32_xor(rt::u32_xor(rt::u32_rotr(w2, 17), rt::u32_rotr(w2, 19)), rt::u32_shr(w2, 10));
            let val: UInt32 = w16 + s0 + w7 + s1;
            rt::arr_set(w, i, val);
            i = i + 1;
        }

        let mut a: UInt32 = h0;
        let mut b: UInt32 = h1;
        let mut c: UInt32 = h2;
        let mut d: UInt32 = h3;
        let mut e: UInt32 = h4;
        let mut f: UInt32 = h5;
        let mut g: UInt32 = h6;
        let mut h: UInt32 = h7;

        let mut r = 0;
        while r < 64 {
            let sig1: UInt32 = rt::u32_xor(rt::u32_xor(rt::u32_rotr(e, 6), rt::u32_rotr(e, 11)), rt::u32_rotr(e, 25));
            let ch: UInt32 = rt::u32_xor(rt::u32_and(e, f), rt::u32_and(rt::u32_not(e), g));
            let kr: UInt32 = rt::arr_get(k, r);
            let wr: UInt32 = rt::arr_get(w, r);
            let temp1: UInt32 = h + sig1 + ch + kr + wr;
            let sig0: UInt32 = rt::u32_xor(rt::u32_xor(rt::u32_rotr(a, 2), rt::u32_rotr(a, 13)), rt::u32_rotr(a, 22));
            let maj: UInt32 = rt::u32_xor(rt::u32_xor(rt::u32_and(a, b), rt::u32_and(a, c)), rt::u32_and(b, c));
            let temp2: UInt32 = sig0 + maj;

            h = g;
            g = f;
            f = e;
            e = d + temp1;
            d = c;
            c = b;
            b = a;
            a = temp1 + temp2;
            r = r + 1;
        }

        h0 = h0 + a;
        h1 = h1 + b;
        h2 = h2 + c;
        h3 = h3 + d;
        h4 = h4 + e;
        h5 = h5 + f;
        h6 = h6 + g;
        h7 = h7 + h;
        off = off + 64;
    }

    let out = rt::buf_new(32);
    rt::buf_push_str(out, bytes::put_u32_be(h0));
    rt::buf_push_str(out, bytes::put_u32_be(h1));
    rt::buf_push_str(out, bytes::put_u32_be(h2));
    rt::buf_push_str(out, bytes::put_u32_be(h3));
    rt::buf_push_str(out, bytes::put_u32_be(h4));
    rt::buf_push_str(out, bytes::put_u32_be(h5));
    rt::buf_push_str(out, bytes::put_u32_be(h6));
    rt::buf_push_str(out, bytes::put_u32_be(h7));
    rt::buf_contents(out)
}

/// FIPS 180-4 SHA-256 returning a lowercase 64-character hex digest.
pub fn sha256_hex(msg: String) -> String {
    encoding::hex_encode(sha256_bytes(msg))
}

/// RFC 2104 HMAC-SHA256 returning the raw 32-byte MAC (Go `crypto/hmac`).
pub fn hmac_sha256_bytes(key: String, msg: String) -> String {
    let block_size = 64;
    let norm_key = if rt::str_len(key) > block_size { sha256_bytes(key) } else { key };
    let padded_key = norm_key ++ bytes::repeat_byte(0, block_size - rt::str_len(norm_key));

    let ipad = rt::buf_new(block_size);
    let opad = rt::buf_new(block_size);
    let mut i = 0;
    while i < block_size {
        let kb = rt::str_byte_at(padded_key, i);
        rt::buf_push_byte(ipad, rt::bit_xor(kb, 0x36));
        rt::buf_push_byte(opad, rt::bit_xor(kb, 0x5c));
        i = i + 1;
    }
    let inner = sha256_bytes(rt::buf_contents(ipad) ++ msg);
    sha256_bytes(rt::buf_contents(opad) ++ inner)
}

/// RFC 2104 HMAC-SHA256 returning a lowercase 64-character hex MAC.
pub fn hmac_sha256_hex(key: String, msg: String) -> String {
    encoding::hex_encode(hmac_sha256_bytes(key, msg))
}

/// Constant-time byte comparison (Go `crypto/subtle.ConstantTimeCompare`).
pub fn constant_time_eq(a: String, b: String) -> Bool {
    let la = rt::str_len(a);
    let lb = rt::str_len(b);
    if la != lb {
        false
    } else {
        let mut diff = 0;
        let mut i = 0;
        while i < la {
            diff = rt::bit_or(diff, rt::bit_xor(rt::str_byte_at(a, i), rt::str_byte_at(b, i)));
            i = i + 1;
        }
        diff == 0
    }
}

/// Cryptographically secure random bytes from OS entropy (Go `crypto/rand.Read`).
pub fn random_bytes(n: Int) -> Result<String, String> {
    rt::os_random_bytes(n)
}

/// Cryptographically secure random lowercase hex string of `2 * num_bytes` characters.
pub fn random_hex(num_bytes: Int) -> Result<String, String> {
    match rt::os_random_bytes(num_bytes) {
        Ok(b) => Ok(encoding::hex_encode(b)),
        Err(e) => Err(e),
    }
}

/// Generate a random RFC 4122 Version 4 UUID using OS cryptographic randomness.
pub fn uuid_v4() -> Result<String, String> {
    match rt::os_random_bytes(16) {
        Err(e) => Err(e),
        Ok(raw) => {
            let buf = rt::buf_new(16);
            let mut i = 0;
            while i < 16 {
                let b = rt::str_byte_at(raw, i);
                let patched =
                    if i == 6 { rt::bit_or(rt::bit_and(b, 0x0f), 0x40) }
                    else if i == 8 { rt::bit_or(rt::bit_and(b, 0x3f), 0x80) }
                    else { b };
                rt::buf_push_byte(buf, patched);
                i = i + 1;
            }
            let h = encoding::hex_encode(rt::buf_contents(buf));
            Ok(
                rt::str_sub(h, 0, 8) ++ "-"
                ++ rt::str_sub(h, 8, 4) ++ "-"
                ++ rt::str_sub(h, 12, 4) ++ "-"
                ++ rt::str_sub(h, 16, 4) ++ "-"
                ++ rt::str_sub(h, 20, 12)
            )
        },
    }
}
