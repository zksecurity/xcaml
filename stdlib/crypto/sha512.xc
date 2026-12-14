// std::crypto::sha512 — FIPS 180-4 SHA-512, SHA-384, and RFC 2104 HMAC-SHA512 in pure XCaml.
// Inspired by Go `crypto/sha512` and `crypto/hmac`.

use std::bytes;
use std::collections::numarray;
use std::core::option;
use std::encoding;

fn sha512_k() -> numarray::U64Array {
    numarray::u64_of_list([
        0x428a2f98d728ae22u64, 0x7137449123ef65cdu64, 0xb5c0fbcfec4d3b2fu64, 0xe9b5dba58189dbbcu64,
        0x3956c25bf348b538u64, 0x59f111f1b605d019u64, 0x923f82a4af194f9bu64, 0xab1c5ed5da6d8118u64,
        0xd807aa98a3030242u64, 0x12835b0145706fbeu64, 0x243185be4ee4b28cu64, 0x550c7dc3d5ffb4e2u64,
        0x72be5d74f27b896fu64, 0x80deb1fe3b1696b1u64, 0x9bdc06a725c71235u64, 0xc19bf174cf692694u64,
        0xe49b69c19ef14ad2u64, 0xefbe4786384f25e3u64, 0x0fc19dc68b8cd5b5u64, 0x240ca1cc77ac9c65u64,
        0x2de92c6f592b0275u64, 0x4a7484aa6ea6e483u64, 0x5cb0a9dcbd41fbd4u64, 0x76f988da831153b5u64,
        0x983e5152ee66dfabu64, 0xa831c66d2db43210u64, 0xb00327c898fb213fu64, 0xbf597fc7beef0ee4u64,
        0xc6e00bf33da88fc2u64, 0xd5a79147930aa725u64, 0x06ca6351e003826fu64, 0x142929670a0e6e70u64,
        0x27b70a8546d22ffcu64, 0x2e1b21385c26c926u64, 0x4d2c6dfc5ac42aedu64, 0x53380d139d95b3dfu64,
        0x650a73548baf63deu64, 0x766a0abb3c77b2a8u64, 0x81c2c92e47edaee6u64, 0x92722c851482353bu64,
        0xa2bfe8a14cf10364u64, 0xa81a664bbc423001u64, 0xc24b8b70d0f89791u64, 0xc76c51a30654be30u64,
        0xd192e819d6ef5218u64, 0xd69906245565a910u64, 0xf40e35855771202au64, 0x106aa07032bbd1b8u64,
        0x19a4c116b8d2d0c8u64, 0x1e376c085141ab53u64, 0x2748774cdf8eeb99u64, 0x34b0bcb5e19b48a8u64,
        0x391c0cb3c5c95a63u64, 0x4ed8aa4ae3418acbu64, 0x5b9cca4f7763e373u64, 0x682e6ff3d6b2b8a3u64,
        0x748f82ee5defb2fcu64, 0x78a5636f43172f60u64, 0x84c87814a1f0ab72u64, 0x8cc702081a6439ecu64,
        0x90befffa23631e28u64, 0xa4506cebde82bde9u64, 0xbef9a3f7b2c67915u64, 0xc67178f2e372532bu64,
        0xca273eceea26619cu64, 0xd186b8c721c0c207u64, 0xeada7dd6cde0eb1eu64, 0xf57d4f7fee6ed178u64,
        0x06f067aa72176fbau64, 0x0a637dc5a2c898a6u64, 0x113f9804bef90daeu64, 0x1b710b35131c471bu64,
        0x28db77f523047d84u64, 0x32caab7b40c72493u64, 0x3c9ebe0a15c9bebcu64, 0x431d67c49c100d4cu64,
        0x4cc5d4becb3e42b6u64, 0x597f299cfc657e2au64, 0x5fcb6fab3ad6faecu64, 0x6c44198c4a475817u64,
    ])
}

fn sha512_core(
    msg: String,
    iv0: UInt64,
    iv1: UInt64,
    iv2: UInt64,
    iv3: UInt64,
    iv4: UInt64,
    iv5: UInt64,
    iv6: UInt64,
    iv7: UInt64,
    out_words: Int
) -> String {
    let k = sha512_k();
    let msg_len = rt::str_len(msg);
    let len_u64 = rt::u64_of_int(msg_len);
    let bit_len_hi = rt::u64_shr(len_u64, 61);
    let bit_len_lo = rt::u64_shl(len_u64, 3);

    // Pad message: msg || 0x80 || 0x00... || 128-bit big-endian bit length
    let rem = (msg_len + 1) % 128;
    let pad_zeros = if rem <= 112 { 112 - rem } else { 240 - rem };
    let buf = rt::buf_new(msg_len + 1 + pad_zeros + 16);
    rt::buf_push_str(buf, msg);
    rt::buf_push_byte(buf, 0x80);
    let mut z = 0;
    while z < pad_zeros {
        rt::buf_push_byte(buf, 0);
        z = z + 1;
    }
    rt::buf_push_str(buf, bytes::put_u64_be(bit_len_hi));
    rt::buf_push_str(buf, bytes::put_u64_be(bit_len_lo));
    let padded = rt::buf_contents(buf);
    let total_len = rt::str_len(padded);

    let mut h0 = iv0;
    let mut h1 = iv1;
    let mut h2 = iv2;
    let mut h3 = iv3;
    let mut h4 = iv4;
    let mut h5 = iv5;
    let mut h6 = iv6;
    let mut h7 = iv7;

    // Unboxed contiguous 80 x u64 message schedule (zero boxing, zero GC scanning)
    let w = numarray::u64_make(80, 0u64);
    let mut off = 0;
    while off < total_len {
        let mut i = 0;
        while i < 16 {
            let word = bytes::get_u64_be(padded, off + i * 8).unwrap_or(0u64);
            numarray::u64_set_unchecked(w, i, word);
            i = i + 1;
        }
        while i < 80 {
            let w15 = numarray::u64_get_unchecked(w, i - 15);
            let w2 = numarray::u64_get_unchecked(w, i - 2);
            let w16 = numarray::u64_get_unchecked(w, i - 16);
            let w7 = numarray::u64_get_unchecked(w, i - 7);
            let s0 = rt::u64_xor(
                rt::u64_xor(rt::u64_rotr(w15, 1), rt::u64_rotr(w15, 8)),
                rt::u64_shr(w15, 7)
            );
            let s1 = rt::u64_xor(
                rt::u64_xor(rt::u64_rotr(w2, 19), rt::u64_rotr(w2, 61)),
                rt::u64_shr(w2, 6)
            );
            numarray::u64_set_unchecked(w, i, w16 + s0 + w7 + s1);
            i = i + 1;
        }

        let mut a = h0;
        let mut b = h1;
        let mut c = h2;
        let mut d = h3;
        let mut e = h4;
        let mut f = h5;
        let mut g = h6;
        let mut h = h7;

        let mut r = 0;
        while r < 80 {
            let sig1 = rt::u64_xor(
                rt::u64_xor(rt::u64_rotr(e, 14), rt::u64_rotr(e, 18)),
                rt::u64_rotr(e, 41)
            );
            let ch = rt::u64_xor(rt::u64_and(e, f), rt::u64_and(rt::u64_not(e), g));
            let kr = numarray::u64_get_unchecked(k, r);
            let wr = numarray::u64_get_unchecked(w, r);
            let temp1 = h + sig1 + ch + kr + wr;

            let sig0 = rt::u64_xor(
                rt::u64_xor(rt::u64_rotr(a, 28), rt::u64_rotr(a, 34)),
                rt::u64_rotr(a, 39)
            );
            let maj = rt::u64_xor(
                rt::u64_xor(rt::u64_and(a, b), rt::u64_and(a, c)),
                rt::u64_and(b, c)
            );
            let temp2 = sig0 + maj;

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
        off = off + 128;
    }

    let out = rt::buf_new(out_words * 8);
    rt::buf_push_str(out, bytes::put_u64_be(h0));
    rt::buf_push_str(out, bytes::put_u64_be(h1));
    rt::buf_push_str(out, bytes::put_u64_be(h2));
    rt::buf_push_str(out, bytes::put_u64_be(h3));
    rt::buf_push_str(out, bytes::put_u64_be(h4));
    rt::buf_push_str(out, bytes::put_u64_be(h5));
    if out_words >= 8 {
        rt::buf_push_str(out, bytes::put_u64_be(h6));
        rt::buf_push_str(out, bytes::put_u64_be(h7));
    }
    rt::buf_contents(out)
}

/// FIPS 180-4 SHA-512 returning the raw 64-byte digest (Go `crypto/sha512.Sum512`).
pub fn sha512_bytes(msg: String) -> String {
    sha512_core(
        msg,
        0x6a09e667f3bcc908u64,
        0xbb67ae8584caa73bu64,
        0x3c6ef372fe94f82bu64,
        0xa54ff53a5f1d36f1u64,
        0x510e527fade682d1u64,
        0x9b05688c2b3e6c1fu64,
        0x1f83d9abfb41bd6bu64,
        0x5be0cd19137e2179u64,
        8
    )
}

/// FIPS 180-4 SHA-512 returning a lowercase 128-character hex digest.
pub fn sha512_hex(msg: String) -> String {
    encoding::hex_encode(sha512_bytes(msg))
}

/// FIPS 180-4 SHA-384 returning the raw 48-byte digest (Go `crypto/sha512.Sum384`).
pub fn sha384_bytes(msg: String) -> String {
    sha512_core(
        msg,
        0xcbbb9d5dc1059ed8u64,
        0x629a292a367cd507u64,
        0x9159015a3070dd17u64,
        0x152fecd8f70e5939u64,
        0x67332667ffc00b31u64,
        0x8eb44a8768581511u64,
        0xdb0c2e0d64f98fa7u64,
        0x47b5481dbefa4fa4u64,
        6
    )
}

/// FIPS 180-4 SHA-384 returning a lowercase 96-character hex digest.
pub fn sha384_hex(msg: String) -> String {
    encoding::hex_encode(sha384_bytes(msg))
}

/// RFC 2104 HMAC-SHA512 returning the raw 64-byte MAC (128-byte block size).
pub fn hmac_sha512_bytes(key: String, msg: String) -> String {
    let block_size = 128;
    let norm_key = if rt::str_len(key) > block_size { sha512_bytes(key) } else { key };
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
    let inner = sha512_bytes(rt::buf_contents(ipad) ++ msg);
    sha512_bytes(rt::buf_contents(opad) ++ inner)
}

/// RFC 2104 HMAC-SHA512 returning a lowercase 128-character hex MAC.
pub fn hmac_sha512_hex(key: String, msg: String) -> String {
    encoding::hex_encode(hmac_sha512_bytes(key, msg))
}
