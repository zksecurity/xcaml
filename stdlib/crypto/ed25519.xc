// std::crypto::ed25519 — RFC 8032 Ed25519 digital signatures in pure XCaml.
// Inspired by Go `crypto/ed25519` with Rust-style `Result` error handling.

use std::math::bigint;
use std::crypto::sha256;
use std::crypto::sha512;

fn must_hex(s: String) -> bigint::BigInt {
    match bigint::from_hex(s) {
        Ok(v) => v,
        Err(_) => bigint::zero(),
    }
}

// Field prime p = 2^255 - 19
let ed_p: bigint::BigInt = must_hex("7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffed");
// Group order L = 2^252 + 27742317777372353535851937790883648493
let ed_l: bigint::BigInt = must_hex("1000000000000000000000000000000014def9dea2f79cd65812631a5cf5d3ed");
// Curve parameter d = -121665 / 121666 mod p, and 2 * d mod p
let ed_d: bigint::BigInt = must_hex("52036cee2b6ffe738cc740797779e89800700a4d4141d8ab75eb4dca135978a3");
let ed_d2: bigint::BigInt = must_hex("2406d9dc56dffce7198e80f2eef3d13000e0149a8283b156ebd69b9426b2f159");
// Basepoint B = (Bx, By)
let ed_bx: bigint::BigInt = must_hex("216936d3cd6e53fec0a4e231fdd6dc5c692cc7609525a7b2c9562d608f25d51a");
let ed_by: bigint::BigInt = must_hex("6666666666666666666666666666666666666666666666666666666666666658");
// sqrt(-1) = 2^((p - 1) / 4) mod p
let ed_sqrt_m1: bigint::BigInt = must_hex("2b8324804fc1df0b2b4d00993dfbd7a72f431806ad2fe478c4ee1b274a0ea0b0");
// (p + 3) / 8 = 2^252 - 2
let ed_p3_8: bigint::BigInt = must_hex("ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe");

type ExtPoint = {
    x: bigint::BigInt,
    y: bigint::BigInt,
    z: bigint::BigInt,
    t: bigint::BigInt,
};

fn fe_mod(a: bigint::BigInt) -> bigint::BigInt {
    match bigint::modulo(a, ed_p) {
        Ok(v) => v,
        Err(_) => bigint::zero(),
    }
}

fn fe_add(a: bigint::BigInt, b: bigint::BigInt) -> bigint::BigInt {
    let s = bigint::add(a, b);
    if bigint::cmp(s, ed_p) >= 0 { bigint::sub(s, ed_p) } else { s }
}

fn fe_sub(a: bigint::BigInt, b: bigint::BigInt) -> bigint::BigInt {
    let d = bigint::sub(a, b);
    if bigint::is_neg(d) { bigint::add(d, ed_p) } else { d }
}

fn fe_mul(a: bigint::BigInt, b: bigint::BigInt) -> bigint::BigInt {
    fe_mod(bigint::mul(a, b))
}

fn fe_inv(a: bigint::BigInt) -> bigint::BigInt {
    match bigint::mod_inv(a, ed_p) {
        Ok(v) => v,
        Err(_) => bigint::zero(),
    }
}

fn mod_l(a: bigint::BigInt) -> bigint::BigInt {
    match bigint::modulo(a, ed_l) {
        Ok(v) => v,
        Err(_) => bigint::zero(),
    }
}

fn point_identity() -> ExtPoint {
    { x: bigint::zero(), y: bigint::one(), z: bigint::one(), t: bigint::zero() }
}

fn point_base() -> ExtPoint {
    { x: ed_bx, y: ed_by, z: bigint::one(), t: fe_mul(ed_bx, ed_by) }
}

// Complete unified extended twisted Edwards addition (RFC 8032 Section 5.1.4)
fn point_add(p1: ExtPoint, p2: ExtPoint) -> ExtPoint {
    let a = fe_mul(fe_sub(p1.y, p1.x), fe_sub(p2.y, p2.x));
    let b = fe_mul(fe_add(p1.y, p1.x), fe_add(p2.y, p2.x));
    let c = fe_mul(fe_mul(p1.t, ed_d2), p2.t);
    let d = fe_mul(fe_add(p1.z, p1.z), p2.z);
    let e = fe_sub(b, a);
    let f = fe_sub(d, c);
    let g = fe_add(d, c);
    let h = fe_add(b, a);
    {
        x: fe_mul(e, f),
        y: fe_mul(g, h),
        z: fe_mul(f, g),
        t: fe_mul(e, h),
    }
}

// Dedicated extended twisted Edwards doubling (RFC 8032 Section 5.1.4)
fn point_double(p1: ExtPoint) -> ExtPoint {
    let a = fe_mul(p1.x, p1.x);
    let b = fe_mul(p1.y, p1.y);
    let zz = fe_mul(p1.z, p1.z);
    let c = fe_add(zz, zz);
    let h = fe_add(a, b);
    let xy = fe_add(p1.x, p1.y);
    let e = fe_sub(h, fe_mul(xy, xy));
    let g = fe_sub(a, b);
    let f = fe_add(c, g);
    {
        x: fe_mul(e, f),
        y: fe_mul(g, h),
        z: fe_mul(f, g),
        t: fe_mul(e, h),
    }
}

fn point_eq(p1: ExtPoint, p2: ExtPoint) -> Bool {
    let x1z2 = fe_mul(p1.x, p2.z);
    let x2z1 = fe_mul(p2.x, p1.z);
    let y1z2 = fe_mul(p1.y, p2.z);
    let y2z1 = fe_mul(p2.y, p1.z);
    bigint::eq(x1z2, x2z1) && bigint::eq(y1z2, y2z1)
}

fn scalar_mult(s: bigint::BigInt, pt: ExtPoint) -> ExtPoint {
    let mut acc = point_identity();
    let mut i = bigint::bit_len(s) - 1;
    while i >= 0 {
        acc = point_double(acc);
        if bigint::bit(s, i) == 1 {
            acc = point_add(acc, pt);
        }
        i = i - 1;
    }
    acc
}

fn point_encode(pt: ExtPoint) -> String {
    let zinv = fe_inv(pt.z);
    let x = fe_mul(pt.x, zinv);
    let y = fe_mul(pt.y, zinv);
    let y_bytes = bigint::to_bytes_le(y, 32);
    let x_sign = bigint::bit(x, 0);
    let buf = rt::buf_new(32);
    let mut i = 0;
    while i < 31 {
        rt::buf_push_byte(buf, rt::str_byte_at(y_bytes, i));
        i = i + 1;
    }
    let last = rt::str_byte_at(y_bytes, 31);
    let patched = if x_sign == 1 { rt::bit_or(last, 0x80) } else { rt::bit_and(last, 0x7f) };
    rt::buf_push_byte(buf, patched);
    rt::buf_contents(buf)
}

fn point_decode(s: String) -> Option<ExtPoint> {
    if rt::str_len(s) != 32 {
        None
    } else {
        let last_byte = rt::str_byte_at(s, 31);
        let sign = rt::bit_and(rt::bit_shr(last_byte, 7), 1);
        let buf = rt::buf_new(32);
        let mut i = 0;
        while i < 31 {
            rt::buf_push_byte(buf, rt::str_byte_at(s, i));
            i = i + 1;
        }
        rt::buf_push_byte(buf, rt::bit_and(last_byte, 0x7f));
        let y = bigint::from_bytes_le(rt::buf_contents(buf));

        if bigint::cmp(y, ed_p) >= 0 {
            None
        } else {
            let y2 = fe_mul(y, y);
            let u = fe_sub(y2, bigint::one());
            let v = fe_add(fe_mul(ed_d, y2), bigint::one());
            if bigint::is_zero(v) {
                None
            } else {
                let x2 = fe_mul(u, fe_inv(v));
                if bigint::is_zero(x2) {
                    if sign == 1 {
                        None
                    } else {
                        Some({ x: bigint::zero(), y: y, z: bigint::one(), t: bigint::zero() })
                    }
                } else {
                    match bigint::mod_pow(x2, ed_p3_8, ed_p) {
                        Err(_) => None,
                        Ok(x_cand) => {
                            let x_root =
                                if bigint::eq(fe_mul(x_cand, x_cand), x2) {
                                    Some(x_cand)
                                } else {
                                    let x_alt = fe_mul(x_cand, ed_sqrt_m1);
                                    if bigint::eq(fe_mul(x_alt, x_alt), x2) {
                                        Some(x_alt)
                                    } else {
                                        None
                                    }
                                };
                            match x_root {
                                None => None,
                                Some(xr) => {
                                    let x = if bigint::bit(xr, 0) != sign { bigint::sub(ed_p, xr) } else { xr };
                                    Some({ x: x, y: y, z: bigint::one(), t: fe_mul(x, y) })
                                },
                            }
                        },
                    }
                }
            }
        }
    }
}

fn expand_seed(seed32: String) -> (bigint::BigInt, String) {
    let h = sha512::sha512_bytes(seed32);
    let buf = rt::buf_new(32);
    let mut i = 0;
    while i < 32 {
        let b = rt::str_byte_at(h, i);
        let patched =
            if i == 0 {
                rt::bit_and(b, 248)
            } else if i == 31 {
                rt::bit_or(rt::bit_and(b, 63), 64)
            } else {
                b
            };
        rt::buf_push_byte(buf, patched);
        i = i + 1;
    }
    let s = bigint::from_bytes_le(rt::buf_contents(buf));
    let prefix = rt::str_sub(h, 32, 32);
    (s, prefix)
}

/// Derive the 32-byte Ed25519 public key from a 32-byte private seed (RFC 8032 Section 5.1.5).
pub fn public_key(seed32: String) -> Result<String, String> {
    if rt::str_len(seed32) != 32 {
        Err("ed25519::public_key: seed must be 32 bytes")
    } else {
        let (s, _) = expand_seed(seed32);
        let a_pt = scalar_mult(s, point_base());
        Ok(point_encode(a_pt))
    }
}

/// Sign `msg` with a 32-byte Ed25519 private seed, returning the 64-byte signature (RFC 8032 Section 5.1.6).
pub fn sign(seed32: String, msg: String) -> Result<String, String> {
    if rt::str_len(seed32) != 32 {
        Err("ed25519::sign: seed must be 32 bytes")
    } else {
        let base = point_base();
        let (s, prefix) = expand_seed(seed32);
        let a_bytes = point_encode(scalar_mult(s, base));

        let r_hash = sha512::sha512_bytes(prefix ++ msg);
        let r = mod_l(bigint::from_bytes_le(r_hash));
        let r_bytes = point_encode(scalar_mult(r, base));

        let k_hash = sha512::sha512_bytes(r_bytes ++ a_bytes ++ msg);
        let k = mod_l(bigint::from_bytes_le(k_hash));

        let sig_s = mod_l(bigint::add(r, bigint::mul(k, s)));
        let s_bytes = bigint::to_bytes_le(sig_s, 32);
        Ok(r_bytes ++ s_bytes)
    }
}

/// Verify a 64-byte Ed25519 signature over `msg` against a 32-byte public key (RFC 8032 Section 5.1.7).
pub fn verify(public_key32: String, msg: String, sig64: String) -> Bool {
    if rt::str_len(public_key32) != 32 || rt::str_len(sig64) != 64 {
        false
    } else {
        match point_decode(public_key32) {
            None => false,
            Some(a_pt) => {
                let r_bytes = rt::str_sub(sig64, 0, 32);
                let s_bytes = rt::str_sub(sig64, 32, 32);
                let sig_s = bigint::from_bytes_le(s_bytes);
                if bigint::cmp(sig_s, ed_l) >= 0 {
                    false
                } else {
                    match point_decode(r_bytes) {
                        None => false,
                        Some(r_pt) => {
                            let k_hash = sha512::sha512_bytes(r_bytes ++ public_key32 ++ msg);
                            let k = mod_l(bigint::from_bytes_le(k_hash));
                            let lhs = scalar_mult(sig_s, point_base());
                            let rhs = point_add(r_pt, scalar_mult(k, a_pt));
                            point_eq(lhs, rhs)
                        },
                    }
                }
            },
        }
    }
}

/// Generate a fresh Ed25519 keypair `(seed32, public_key32)` using OS cryptographic randomness.
pub fn generate_keypair() -> Result<(String, String), String> {
    match sha256::random_bytes(32) {
        Err(e) => Err(e),
        Ok(seed) => {
            match public_key(seed) {
                Err(e) => Err(e),
                Ok(pub_key) => Ok((seed, pub_key)),
            }
        },
    }
}
