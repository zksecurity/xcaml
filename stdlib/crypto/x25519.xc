// std::crypto::x25519 — RFC 7748 X25519 Elliptic Curve Diffie-Hellman in pure XCaml.
// Inspired by Go `crypto/ecdh` (X25519) with Rust-style `Result` error handling.

use std::math::bigint;
use std::crypto::sha256;

fn field_p() -> bigint::BigInt {
    bigint::sub(bigint::pow(bigint::from_int(2), 255), bigint::from_int(19))
}

fn fe_mod(a: bigint::BigInt, p: bigint::BigInt) -> bigint::BigInt {
    match bigint::modulo(a, p) {
        Ok(v) => v,
        Err(_) => bigint::zero(),
    }
}

fn fe_add(a: bigint::BigInt, b: bigint::BigInt, p: bigint::BigInt) -> bigint::BigInt {
    let s = bigint::add(a, b);
    if bigint::cmp(s, p) >= 0 { bigint::sub(s, p) } else { s }
}

fn fe_sub(a: bigint::BigInt, b: bigint::BigInt, p: bigint::BigInt) -> bigint::BigInt {
    let d = bigint::sub(a, b);
    if bigint::is_neg(d) { bigint::add(d, p) } else { d }
}

fn fe_mul(a: bigint::BigInt, b: bigint::BigInt, p: bigint::BigInt) -> bigint::BigInt {
    fe_mod(bigint::mul(a, b), p)
}

fn fe_inv(a: bigint::BigInt, p: bigint::BigInt) -> bigint::BigInt {
    if bigint::is_zero(a) {
        bigint::zero()
    } else {
        match bigint::mod_inv(a, p) {
            Ok(v) => v,
            Err(_) => bigint::zero(),
        }
    }
}

fn clamp_scalar(scalar32: String) -> bigint::BigInt {
    let buf = rt::buf_new(32);
    let mut i = 0;
    while i < 32 {
        let b = rt::str_byte_at(scalar32, i);
        let patched =
            if i == 0 {
                rt::bit_and(b, 248)
            } else if i == 31 {
                rt::bit_or(rt::bit_and(b, 127), 64)
            } else {
                b
            };
        rt::buf_push_byte(buf, patched);
        i = i + 1;
    }
    bigint::from_bytes_le(rt::buf_contents(buf))
}

fn decode_u_coordinate(u_coord32: String, p: bigint::BigInt) -> bigint::BigInt {
    let buf = rt::buf_new(32);
    let mut i = 0;
    while i < 32 {
        let b = rt::str_byte_at(u_coord32, i);
        let patched = if i == 31 { rt::bit_and(b, 127) } else { b };
        rt::buf_push_byte(buf, patched);
        i = i + 1;
    }
    fe_mod(bigint::from_bytes_le(rt::buf_contents(buf)), p)
}

/// RFC 7748 X25519 scalar multiplication: clamps `scalar32` and computes `X25519(scalar, u_coord)`.
pub fn scalar_mult(scalar32: String, u_coord32: String) -> Result<String, String> {
    if rt::str_len(scalar32) != 32 {
        Err("x25519::scalar_mult: scalar must be 32 bytes")
    } else if rt::str_len(u_coord32) != 32 {
        Err("x25519::scalar_mult: u-coordinate must be 32 bytes")
    } else {
        let p = field_p();
        let a24 = bigint::from_int(121665);
        let k = clamp_scalar(scalar32);
        let x1 = decode_u_coordinate(u_coord32, p);

        let mut x2 = bigint::one();
        let mut z2 = bigint::zero();
        let mut x3 = x1;
        let mut z3 = bigint::one();
        let mut swap = 0;

        let mut t = 254;
        while t >= 0 {
            let kt = bigint::bit(k, t);
            swap = rt::bit_xor(swap, kt);
            if swap != 0 {
                let tx = x2;
                x2 = x3;
                x3 = tx;
                let tz = z2;
                z2 = z3;
                z3 = tz;
            }
            swap = kt;

            let a = fe_add(x2, z2, p);
            let aa = fe_mul(a, a, p);
            let b = fe_sub(x2, z2, p);
            let bb = fe_mul(b, b, p);
            let e = fe_sub(aa, bb, p);
            let c = fe_add(x3, z3, p);
            let d = fe_sub(x3, z3, p);
            let da = fe_mul(d, a, p);
            let cb = fe_mul(c, b, p);

            let da_plus_cb = fe_add(da, cb, p);
            let da_minus_cb = fe_sub(da, cb, p);
            x3 = fe_mul(da_plus_cb, da_plus_cb, p);
            z3 = fe_mul(x1, fe_mul(da_minus_cb, da_minus_cb, p), p);
            x2 = fe_mul(aa, bb, p);
            z2 = fe_mul(e, fe_add(aa, fe_mul(a24, e, p), p), p);

            t = t - 1;
        }

        if swap != 0 {
            let tx = x2;
            x2 = x3;
            x3 = tx;
            let tz = z2;
            z2 = z3;
            z3 = tz;
        }

        let res = fe_mul(x2, fe_inv(z2, p), p);
        Ok(bigint::to_bytes_le(res, 32))
    }
}

fn basepoint_u() -> String {
    let buf = rt::buf_new(32);
    rt::buf_push_byte(buf, 9);
    let mut i = 1;
    while i < 32 {
        rt::buf_push_byte(buf, 0);
        i = i + 1;
    }
    rt::buf_contents(buf)
}

/// Derive the 32-byte X25519 public key from a 32-byte private key using basepoint `u = 9`.
pub fn public_key(private_key32: String) -> Result<String, String> {
    if rt::str_len(private_key32) != 32 {
        Err("x25519::public_key: private key must be 32 bytes")
    } else {
        scalar_mult(private_key32, basepoint_u())
    }
}

/// Generate a fresh X25519 keypair `(private_key32, public_key32)` using OS cryptographic randomness.
pub fn generate_keypair() -> Result<(String, String), String> {
    match sha256::random_bytes(32) {
        Err(e) => Err(e),
        Ok(priv_key) => {
            match public_key(priv_key) {
                Err(e) => Err(e),
                Ok(pub_key) => Ok((priv_key, pub_key)),
            }
        },
    }
}
