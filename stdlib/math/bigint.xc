// std::math::bigint — Arbitrary-precision signed integers in pure XCaml.
// Inspired by Go `math/big` with Rust-style `Result` error handling.
// Representation: sign-magnitude with little-endian base 2^28 limbs so that
// limb * limb < 2^56 fits cleanly in 63-bit OCaml Int with zero overflow.

pub type BigInt = {
    neg: Bool,
    limbs: Array<Int>,
};

let base_bits: Int = 28;
let base: Int = 268435456;
let base_mask: Int = 268435455;
let half_base: Int = 134217728;
let hex_chars: String = "0123456789abcdef";

fn trim_limbs(limbs: Array<Int>) -> Array<Int> {
    let mut len = rt::arr_length(limbs);
    while len > 0 && rt::arr_get(limbs, len - 1) == 0 {
        len = len - 1;
    }
    if len == rt::arr_length(limbs) {
        limbs
    } else {
        let out = rt::arr_make(len, 0);
        let mut i = 0;
        while i < len {
            rt::arr_set(out, i, rt::arr_get(limbs, i));
            i = i + 1;
        }
        out
    }
}

fn make_bigint(neg: Bool, limbs: Array<Int>) -> BigInt {
    let t = trim_limbs(limbs);
    if rt::arr_length(t) == 0 {
        { neg: false, limbs: t }
    } else {
        { neg: neg, limbs: t }
    }
}

/// Return the BigInt value 0.
pub fn zero() -> BigInt {
    { neg: false, limbs: rt::arr_make(0, 0) }
}

/// Return the BigInt value 1.
pub fn one() -> BigInt {
    let a = rt::arr_make(1, 1);
    { neg: false, limbs: a }
}

/// Convert a signed machine `Int` into a `BigInt` (handles `min_int` safely).
pub fn from_int(n: Int) -> BigInt {
    if n == 0 {
        zero()
    } else if n > 0 {
        let mut cur = n;
        let tmp = rt::arr_make(3, 0);
        let mut idx = 0;
        while cur > 0 {
            rt::arr_set(tmp, idx, cur % base);
            cur = cur / base;
            idx = idx + 1;
        }
        make_bigint(false, tmp)
    } else {
        // Avoid `-min_int` overflow by dividing before negating
        let tmp = rt::arr_make(3, 0);
        let r0 = -(n % base);
        let mut cur = -(n / base);
        rt::arr_set(tmp, 0, r0);
        let mut idx = 1;
        while cur > 0 {
            rt::arr_set(tmp, idx, cur % base);
            cur = cur / base;
            idx = idx + 1;
        }
        make_bigint(true, tmp)
    }
}

/// Return `true` if `a == 0`.
pub fn is_zero(a: BigInt) -> Bool {
    rt::arr_length(a.limbs) == 0
}

/// Return `true` if `a < 0`.
pub fn is_neg(a: BigInt) -> Bool {
    a.neg && rt::arr_length(a.limbs) > 0
}

/// Return `true` if `a` is even (0 is even).
pub fn is_even(a: BigInt) -> Bool {
    if rt::arr_length(a.limbs) == 0 {
        true
    } else {
        rt::bit_and(rt::arr_get(a.limbs, 0), 1) == 0
    }
}

/// Negate a `BigInt`.
pub fn neg(a: BigInt) -> BigInt {
    if is_zero(a) {
        a
    } else {
        { neg: !a.neg, limbs: a.limbs }
    }
}

/// Absolute value of a `BigInt`.
pub fn abs(a: BigInt) -> BigInt {
    if a.neg {
        { neg: false, limbs: a.limbs }
    } else {
        a
    }
}

fn cmp_mag(a: Array<Int>, b: Array<Int>) -> Int {
    let la = rt::arr_length(a);
    let lb = rt::arr_length(b);
    if la < lb {
        -1
    } else if la > lb {
        1
    } else {
        let mut i = la - 1;
        let mut res = 0;
        while i >= 0 && res == 0 {
            let va = rt::arr_get(a, i);
            let vb = rt::arr_get(b, i);
            if va < vb {
                res = -1;
            } else if va > vb {
                res = 1;
            }
            i = i - 1;
        }
        res
    }
}

/// Compare two `BigInt` values, returning `-1` if `a < b`, `0` if `a == b`, or `1` if `a > b`.
pub fn cmp(a: BigInt, b: BigInt) -> Int {
    if a.neg != b.neg {
        if a.neg { -1 } else { 1 }
    } else {
        let c = cmp_mag(a.limbs, b.limbs);
        if a.neg { -c } else { c }
    }
}

/// Return `true` if `a == b`.
pub fn eq(a: BigInt, b: BigInt) -> Bool {
    cmp(a, b) == 0
}

fn add_mag(a: Array<Int>, b: Array<Int>) -> Array<Int> {
    let la = rt::arr_length(a);
    let lb = rt::arr_length(b);
    let max_len = if la > lb { la } else { lb };
    let out = rt::arr_make(max_len + 1, 0);
    let mut carry = 0;
    let mut i = 0;
    while i < max_len {
        let va = if i < la { rt::arr_get(a, i) } else { 0 };
        let vb = if i < lb { rt::arr_get(b, i) } else { 0 };
        let sum = va + vb + carry;
        if sum >= base {
            rt::arr_set(out, i, sum - base);
            carry = 1;
        } else {
            rt::arr_set(out, i, sum);
            carry = 0;
        }
        i = i + 1;
    }
    rt::arr_set(out, max_len, carry);
    trim_limbs(out)
}

// Assumes cmp_mag(a, b) >= 0
fn sub_mag(a: Array<Int>, b: Array<Int>) -> Array<Int> {
    let la = rt::arr_length(a);
    let lb = rt::arr_length(b);
    let out = rt::arr_make(la, 0);
    let mut borrow = 0;
    let mut i = 0;
    while i < la {
        let va = rt::arr_get(a, i);
        let vb = if i < lb { rt::arr_get(b, i) } else { 0 };
        let diff = va - vb - borrow;
        if diff < 0 {
            rt::arr_set(out, i, diff + base);
            borrow = 1;
        } else {
            rt::arr_set(out, i, diff);
            borrow = 0;
        }
        i = i + 1;
    }
    trim_limbs(out)
}

/// Add two `BigInt` values.
pub fn add(a: BigInt, b: BigInt) -> BigInt {
    if is_zero(a) {
        b
    } else if is_zero(b) {
        a
    } else if a.neg == b.neg {
        make_bigint(a.neg, add_mag(a.limbs, b.limbs))
    } else {
        let c = cmp_mag(a.limbs, b.limbs);
        if c == 0 {
            zero()
        } else if c > 0 {
            make_bigint(a.neg, sub_mag(a.limbs, b.limbs))
        } else {
            make_bigint(b.neg, sub_mag(b.limbs, a.limbs))
        }
    }
}

/// Subtract `b` from `a` (`a - b`).
pub fn sub(a: BigInt, b: BigInt) -> BigInt {
    add(a, neg(b))
}

fn mul_mag(a: Array<Int>, b: Array<Int>) -> Array<Int> {
    let la = rt::arr_length(a);
    let lb = rt::arr_length(b);
    if la == 0 || lb == 0 {
        rt::arr_make(0, 0)
    } else {
        let out = rt::arr_make(la + lb, 0);
        let mut i = 0;
        while i < la {
            let ai = rt::arr_get(a, i);
            if ai != 0 {
                let mut carry = 0;
                let mut j = 0;
                while j < lb {
                    let prod = rt::arr_get(out, i + j) + ai * rt::arr_get(b, j) + carry;
                    rt::arr_set(out, i + j, rt::bit_and(prod, base_mask));
                    carry = rt::bit_shr(prod, base_bits);
                    j = j + 1;
                }
                rt::arr_set(out, i + lb, rt::arr_get(out, i + lb) + carry);
            }
            i = i + 1;
        }
        trim_limbs(out)
    }
}

/// Multiply two `BigInt` values.
pub fn mul(a: BigInt, b: BigInt) -> BigInt {
    if is_zero(a) || is_zero(b) {
        zero()
    } else {
        make_bigint(a.neg != b.neg, mul_mag(a.limbs, b.limbs))
    }
}

// Multiply magnitude by a small non-negative integer `m < base` and add `add_val < base`.
fn mul_add_small(a: Array<Int>, m: Int, add_val: Int) -> Array<Int> {
    let la = rt::arr_length(a);
    let out = rt::arr_make(la + 1, 0);
    let mut carry = add_val;
    let mut i = 0;
    while i < la {
        let v = rt::arr_get(a, i) * m + carry;
        rt::arr_set(out, i, rt::bit_and(v, base_mask));
        carry = rt::bit_shr(v, base_bits);
        i = i + 1;
    }
    rt::arr_set(out, la, carry);
    trim_limbs(out)
}

// Divide magnitude by a single-limb divisor `1 <= d < base`.
fn div_rem_small(u: Array<Int>, d: Int) -> (Array<Int>, Int) {
    let len = rt::arr_length(u);
    let q = rt::arr_make(len, 0);
    let mut rem = 0;
    let mut i = len - 1;
    while i >= 0 {
        let cur = rem * base + rt::arr_get(u, i);
        rt::arr_set(q, i, cur / d);
        rem = cur % d;
        i = i - 1;
    };
    (trim_limbs(q), rem)
}

// Shift limbs left by `s` bits (`0 <= s < 28`), returning array of length `len + extra`.
fn shl_small(a: Array<Int>, s: Int, extra: Int) -> Array<Int> {
    let len = rt::arr_length(a);
    let out = rt::arr_make(len + extra, 0);
    if s == 0 {
        let mut i = 0;
        while i < len {
            rt::arr_set(out, i, rt::arr_get(a, i));
            i = i + 1;
        }
        out
    } else {
        let rshift = base_bits - s;
        let mut carry = 0;
        let mut i = 0;
        while i < len {
            let v = rt::arr_get(a, i);
            rt::arr_set(out, i, rt::bit_or(rt::bit_and(rt::bit_shl(v, s), base_mask), carry));
            carry = rt::bit_shr(v, rshift);
            i = i + 1;
        }
        if extra > 0 {
            rt::arr_set(out, len, carry);
        }
        out
    }
}

// Shift first `len` limbs right by `s` bits (`0 <= s < 28`).
fn shr_small(a: Array<Int>, len: Int, s: Int) -> Array<Int> {
    let out = rt::arr_make(len, 0);
    if s == 0 {
        let mut i = 0;
        while i < len {
            rt::arr_set(out, i, rt::arr_get(a, i));
            i = i + 1;
        }
        trim_limbs(out)
    } else {
        let lshift = base_bits - s;
        let mut carry = 0;
        let mut i = len - 1;
        while i >= 0 {
            let v = rt::arr_get(a, i);
            rt::arr_set(out, i, rt::bit_or(rt::bit_shr(v, s), carry));
            carry = rt::bit_and(rt::bit_shl(v, lshift), base_mask);
            i = i - 1;
        }
        trim_limbs(out)
    }
}

// Shift magnitude right by arbitrary non-negative bit count `bits`.
fn shr_mag(a: Array<Int>, bits: Int) -> Array<Int> {
    let la = rt::arr_length(a);
    if bits <= 0 || la == 0 {
        a
    } else {
        let limb_shift = bits / base_bits;
        let bit_shift = bits % base_bits;
        if limb_shift >= la {
            rt::arr_make(0, 0)
        } else {
            let new_len = la - limb_shift;
            let sliced = rt::arr_make(new_len, 0);
            let mut i = 0;
            while i < new_len {
                rt::arr_set(sliced, i, rt::arr_get(a, i + limb_shift));
                i = i + 1;
            }
            shr_small(sliced, new_len, bit_shift)
        }
    }
}

// Knuth Algorithm D for unsigned multi-limb division (`u / v`, `u % v`), assuming `v != 0`.
fn div_rem_mag(u: Array<Int>, v: Array<Int>) -> (Array<Int>, Array<Int>) {
    let c = cmp_mag(u, v);
    if c < 0 {
        (rt::arr_make(0, 0), u)
    } else if c == 0 {
        (rt::arr_make(1, 1), rt::arr_make(0, 0))
    } else {
        let m = rt::arr_length(u);
        let n = rt::arr_length(v);
        if n == 1 {
            let (q, rem) = div_rem_small(u, rt::arr_get(v, 0));
            let r_arr = if rem == 0 { rt::arr_make(0, 0) } else { rt::arr_make(1, rem) };
            (q, r_arr)
        } else {
            // D1: Normalize so vn[n - 1] >= base / 2
            let mut s = 0;
            let mut top = rt::arr_get(v, n - 1);
            while top < half_base {
                top = rt::bit_shl(top, 1);
                s = s + 1;
            }
            let vn = shl_small(v, s, 0);
            let un = shl_small(u, s, 1);
            let v1 = rt::arr_get(vn, n - 1);
            let v2 = rt::arr_get(vn, n - 2);

            let q_len = m - n + 1;
            let q = rt::arr_make(q_len, 0);

            // D2..D7: Main loop j = m - n down to 0
            let mut j = m - n;
            while j >= 0 {
                let num = rt::arr_get(un, j + n) * base + rt::arr_get(un, j + n - 1);
                let mut qhat = num / v1;
                let mut rhat = num % v1;

                if qhat >= base {
                    qhat = base - 1;
                    rhat = num - qhat * v1;
                }
                while rhat < base && qhat * v2 > rhat * base + rt::arr_get(un, j + n - 2) {
                    qhat = qhat - 1;
                    rhat = rhat + v1;
                }

                // D4: Multiply and subtract un[j..j+n] -= qhat * vn[0..n-1]
                let mut carry = 0;
                let mut i = 0;
                while i < n {
                    let sub_val = qhat * rt::arr_get(vn, i) + carry;
                    let sub_lo = rt::bit_and(sub_val, base_mask);
                    let sub_hi = rt::bit_shr(sub_val, base_bits);
                    let u_val = rt::arr_get(un, j + i);
                    if u_val >= sub_lo {
                        rt::arr_set(un, j + i, u_val - sub_lo);
                        carry = sub_hi;
                    } else {
                        rt::arr_set(un, j + i, u_val + base - sub_lo);
                        carry = sub_hi + 1;
                    }
                    i = i + 1;
                }
                let top_diff = rt::arr_get(un, j + n) - carry;

                // D6: Rare add-back if qhat was 1 too large
                if top_diff < 0 {
                    qhat = qhat - 1;
                    let mut add_carry = 0;
                    let mut k = 0;
                    while k < n {
                        let sum = rt::arr_get(un, j + k) + rt::arr_get(vn, k) + add_carry;
                        if sum >= base {
                            rt::arr_set(un, j + k, sum - base);
                            add_carry = 1;
                        } else {
                            rt::arr_set(un, j + k, sum);
                            add_carry = 0;
                        }
                        k = k + 1;
                    }
                    rt::arr_set(un, j + n, top_diff + add_carry);
                } else {
                    rt::arr_set(un, j + n, top_diff);
                }

                rt::arr_set(q, j, qhat);
                j = j - 1;
            }

            // D8: Unnormalize remainder
            let r = shr_small(un, n, s);
            (trim_limbs(q), r)
        }
    }
}

/// Truncating division and remainder: returns `(q, r)` such that `a = q * b + r`
/// with `|r| < |b|` and `r` having the same sign as `a` (or 0).
pub fn div_rem(a: BigInt, b: BigInt) -> Result<(BigInt, BigInt), String> {
    if is_zero(b) {
        Err("bigint::div_rem: division by zero")
    } else if is_zero(a) {
        Ok((zero(), zero()))
    } else {
        let (q_mag, r_mag) = div_rem_mag(a.limbs, b.limbs);
        let q = make_bigint(a.neg != b.neg, q_mag);
        let r = make_bigint(a.neg, r_mag);
        Ok((q, r))
    }
}

/// Euclidean modulo returning a non-negative result in `[0, m)`.
/// Returns `Err` if `m <= 0`.
pub fn modulo(a: BigInt, m: BigInt) -> Result<BigInt, String> {
    if cmp(m, zero()) <= 0 {
        Err("bigint::modulo: modulus must be positive")
    } else {
        match div_rem(a, m) {
            Err(e) => Err(e),
            Ok((_, r)) => {
                if is_neg(r) {
                    Ok(add(r, m))
                } else {
                    Ok(r)
                }
            },
        }
    }
}

/// Return the bit length of `|a|` (`0` for `0`).
pub fn bit_len(a: BigInt) -> Int {
    let len = rt::arr_length(a.limbs);
    if len == 0 {
        0
    } else {
        let mut top = rt::arr_get(a.limbs, len - 1);
        let mut bits = 0;
        while top > 0 {
            top = rt::bit_shr(top, 1);
            bits = bits + 1;
        };
        (len - 1) * base_bits + bits
    }
}

/// Return bit `i` (0-indexed from LSB) of `|a|` as `0` or `1`.
pub fn bit(a: BigInt, i: Int) -> Int {
    if i < 0 {
        0
    } else {
        let li = i / base_bits;
        let lo = i % base_bits;
        if li >= rt::arr_length(a.limbs) {
            0
        } else {
            rt::bit_and(rt::bit_shr(rt::arr_get(a.limbs, li), lo), 1)
        }
    }
}

/// Raise `base_val` to a non-negative integer power `exp`.
pub fn pow(base_val: BigInt, exp: Int) -> BigInt {
    if exp < 0 {
        zero()
    } else if exp == 0 {
        one()
    } else {
        let mut res = one();
        let mut b = base_val;
        let mut e = exp;
        while e > 0 {
            if rt::bit_and(e, 1) == 1 {
                res = mul(res, b);
            }
            e = rt::bit_shr(e, 1);
            if e > 0 {
                b = mul(b, b);
            }
        }
        res
    }
}

/// Modular exponentiation: `(base_val ^ exp) mod modulus`.
/// Returns `Err` if `modulus <= 0` or `exp < 0`.
pub fn mod_pow(base_val: BigInt, exp: BigInt, modulus: BigInt) -> Result<BigInt, String> {
    if cmp(modulus, zero()) <= 0 {
        Err("bigint::mod_pow: modulus must be positive")
    } else if is_neg(exp) {
        Err("bigint::mod_pow: negative exponent")
    } else if eq(modulus, one()) {
        Ok(zero())
    } else {
        match modulo(base_val, modulus) {
            Err(e) => Err(e),
            Ok(b_init) => {
                let mut res = one();
                let mut i = bit_len(exp) - 1;
                let mut err_msg = "";
                while i >= 0 && err_msg == "" {
                    match modulo(mul(res, res), modulus) {
                        Err(e) => { err_msg = e; },
                        Ok(sq) => {
                            if bit(exp, i) == 1 {
                                match modulo(mul(sq, b_init), modulus) {
                                    Err(e) => { err_msg = e; },
                                    Ok(m) => { res = m; },
                                }
                            } else {
                                res = sq;
                            }
                        },
                    }
                    i = i - 1;
                }
                if err_msg != "" { Err(err_msg) } else { Ok(res) }
            },
        }
    }
}

/// Greatest common divisor of `a` and `b` (always non-negative).
pub fn gcd(a: BigInt, b: BigInt) -> BigInt {
    let mut x = abs(a);
    let mut y = abs(b);
    while !is_zero(y) {
        match div_rem(x, y) {
            Ok((_, r)) => {
                x = y;
                y = r;
            },
            Err(_) => {
                y = zero();
            },
        }
    }
    x
}

/// Modular multiplicative inverse `x` in `[0, modulus)` such that `(a * x) mod modulus == 1`.
/// Returns `Err` if `modulus <= 0` or `gcd(a, modulus) != 1`.
pub fn mod_inv(a: BigInt, modulus: BigInt) -> Result<BigInt, String> {
    if cmp(modulus, zero()) <= 0 {
        Err("bigint::mod_inv: modulus must be positive")
    } else if eq(modulus, one()) {
        Ok(zero())
    } else {
        match modulo(a, modulus) {
            Err(e) => Err(e),
            Ok(a_mod) => {
                let mut old_r = modulus;
                let mut r = a_mod;
                let mut old_t = zero();
                let mut t = one();
                while !is_zero(r) {
                    match div_rem(old_r, r) {
                        Ok((q, rem)) => {
                            old_r = r;
                            r = rem;
                            let next_t = sub(old_t, mul(q, t));
                            old_t = t;
                            t = next_t;
                        },
                        Err(_) => {
                            r = zero();
                        },
                    }
                }
                if !eq(old_r, one()) {
                    Err("bigint::mod_inv: modular inverse does not exist")
                } else {
                    modulo(old_t, modulus)
                }
            },
        }
    }
}

// ======================================================================
// Decimal, Hexadecimal, and Binary Conversions
// ======================================================================

/// Parse a base-10 signed integer string (optional leading `-` or `+`).
pub fn from_string(s: String) -> Result<BigInt, String> {
    let n = rt::str_len(s);
    if n == 0 {
        Err("bigint::from_string: empty string")
    } else {
        let mut neg_flag = false;
        let mut idx = 0;
        let first = rt::str_byte_at(s, 0);
        if first == 45 {
            neg_flag = true;
            idx = 1;
        } else if first == 43 {
            idx = 1;
        }
        if idx >= n {
            Err("bigint::from_string: missing digits")
        } else {
            let mut limbs = rt::arr_make(0, 0);
            let mut err_msg = "";
            while idx < n && err_msg == "" {
                let mut chunk = 0;
                let mut mult = 1;
                let mut count = 0;
                while idx < n && count < 8 && err_msg == "" {
                    let b = rt::str_byte_at(s, idx);
                    if b < 48 || b > 57 {
                        err_msg = "bigint::from_string: invalid decimal digit";
                    } else {
                        chunk = chunk * 10 + (b - 48);
                        mult = mult * 10;
                        idx = idx + 1;
                        count = count + 1;
                    }
                }
                if err_msg == "" {
                    limbs = mul_add_small(limbs, mult, chunk);
                }
            }
            if err_msg != "" {
                Err(err_msg)
            } else {
                Ok(make_bigint(neg_flag, limbs))
            }
        }
    }
}

fn push_dec8_padded(buf: rt::Buffer, n: Int) -> Unit {
    let mut div = 10000000;
    let mut rem = n;
    while div >= 1 {
        let d = rem / div;
        rem = rem % div;
        rt::buf_push_byte(buf, 48 + d);
        div = div / 10;
    }
}

/// Format a `BigInt` as a base-10 decimal string.
pub fn to_string(a: BigInt) -> String {
    if is_zero(a) {
        "0"
    } else {
        let mut cur = a.limbs;
        let mut chunks: List<Int> = [];
        while rt::arr_length(cur) > 0 {
            let (q, r) = div_rem_small(cur, 100000000);
            chunks = rt::list_cons(r, chunks);
            cur = q;
        }
        let buf = rt::buf_new(rt::arr_length(a.limbs) * 9 + 2);
        if a.neg {
            rt::buf_push_char(buf, '-');
        }
        match chunks {
            [] => rt::buf_push_char(buf, '0'),
            [first, ..rest] => {
                rt::buf_push_str(buf, int_to_string(first));
                let mut xs = rest;
                let mut more = true;
                while more {
                    match xs {
                        [] => { more = false; },
                        [h, ..t] => {
                            push_dec8_padded(buf, h);
                            xs = t;
                        },
                    }
                }
            },
        }
        rt::buf_contents(buf)
    }
}

fn hex_nibble(b: Int) -> Int {
    if b >= 48 && b <= 57 {
        b - 48
    } else if b >= 97 && b <= 102 {
        b - 87
    } else if b >= 65 && b <= 70 {
        b - 55
    } else {
        -1
    }
}

/// Parse a hexadecimal string with optional leading `-`/`+` and optional `0x`/`0X` prefix.
pub fn from_hex(s: String) -> Result<BigInt, String> {
    let n = rt::str_len(s);
    if n == 0 {
        Err("bigint::from_hex: empty string")
    } else {
        let mut neg_flag = false;
        let mut start = 0;
        let first = rt::str_byte_at(s, 0);
        if first == 45 {
            neg_flag = true;
            start = 1;
        } else if first == 43 {
            start = 1;
        }
        if start + 2 <= n && rt::str_byte_at(s, start) == 48 {
            let second = rt::str_byte_at(s, start + 1);
            if second == 120 || second == 88 {
                start = start + 2;
            }
        }
        let digit_len = n - start;
        if digit_len <= 0 {
            Err("bigint::from_hex: missing hex digits")
        } else {
            // Each base-2^28 limb holds exactly 7 hex digits.
            let num_limbs = (digit_len + 6) / 7;
            let limbs = rt::arr_make(num_limbs, 0);
            let mut err_msg = "";
            let mut pos = n;
            let mut li = 0;
            while pos > start && err_msg == "" {
                let lo_pos = if pos - 7 > start { pos - 7 } else { start };
                let mut val = 0;
                let mut k = lo_pos;
                while k < pos && err_msg == "" {
                    let nib = hex_nibble(rt::str_byte_at(s, k));
                    if nib < 0 {
                        err_msg = "bigint::from_hex: invalid hex digit";
                    } else {
                        val = rt::bit_or(rt::bit_shl(val, 4), nib);
                    }
                    k = k + 1;
                }
                rt::arr_set(limbs, li, val);
                li = li + 1;
                pos = lo_pos;
            }
            if err_msg != "" {
                Err(err_msg)
            } else {
                Ok(make_bigint(neg_flag, limbs))
            }
        }
    }
}

/// Format a `BigInt` as a lowercase hexadecimal string (without `0x` prefix).
pub fn to_hex(a: BigInt) -> String {
    let len = rt::arr_length(a.limbs);
    if len == 0 {
        "0"
    } else {
        let buf = rt::buf_new(len * 7 + 1);
        if a.neg {
            rt::buf_push_char(buf, '-');
        }
        rt::buf_push_str(buf, rt::int_to_hex(rt::arr_get(a.limbs, len - 1)));
        let mut i = len - 2;
        while i >= 0 {
            let v = rt::arr_get(a.limbs, i);
            let mut shift = 24;
            while shift >= 0 {
                let nib = rt::bit_and(rt::bit_shr(v, shift), 15);
                rt::buf_push_char(buf, rt::str_get(hex_chars, nib));
                shift = shift - 4;
            }
            i = i - 1;
        }
        rt::buf_contents(buf)
    }
}

/// Decode unsigned little-endian bytes into a non-negative `BigInt`.
pub fn from_bytes_le(b: String) -> BigInt {
    let n = rt::str_len(b);
    if n == 0 {
        zero()
    } else {
        let num_limbs = (n * 8 + base_bits - 1) / base_bits;
        let limbs = rt::arr_make(num_limbs, 0);
        let mut i = 0;
        while i < n {
            let byte = rt::str_byte_at(b, i);
            let bit_off = i * 8;
            let li = bit_off / base_bits;
            let lo = bit_off % base_bits;
            let cur = rt::arr_get(limbs, li);
            rt::arr_set(limbs, li, rt::bit_or(cur, rt::bit_and(rt::bit_shl(byte, lo), base_mask)));
            if lo > 20 {
                let next_cur = rt::arr_get(limbs, li + 1);
                rt::arr_set(limbs, li + 1, rt::bit_or(next_cur, rt::bit_shr(byte, base_bits - lo)));
            }
            i = i + 1;
        }
        make_bigint(false, limbs)
    }
}

/// Decode unsigned big-endian bytes into a non-negative `BigInt`.
pub fn from_bytes_be(b: String) -> BigInt {
    let n = rt::str_len(b);
    if n == 0 {
        zero()
    } else {
        let num_limbs = (n * 8 + base_bits - 1) / base_bits;
        let limbs = rt::arr_make(num_limbs, 0);
        let mut i = 0;
        while i < n {
            let byte = rt::str_byte_at(b, n - 1 - i);
            let bit_off = i * 8;
            let li = bit_off / base_bits;
            let lo = bit_off % base_bits;
            let cur = rt::arr_get(limbs, li);
            rt::arr_set(limbs, li, rt::bit_or(cur, rt::bit_and(rt::bit_shl(byte, lo), base_mask)));
            if lo > 20 {
                let next_cur = rt::arr_get(limbs, li + 1);
                rt::arr_set(limbs, li + 1, rt::bit_or(next_cur, rt::bit_shr(byte, base_bits - lo)));
            }
            i = i + 1;
        }
        make_bigint(false, limbs)
    }
}

fn byte_at_mag(limbs: Array<Int>, idx: Int) -> Int {
    let len = rt::arr_length(limbs);
    let bit_off = idx * 8;
    let li = bit_off / base_bits;
    let lo = bit_off % base_bits;
    if li >= len {
        0
    } else {
        let low_part = rt::bit_shr(rt::arr_get(limbs, li), lo);
        let combined =
            if lo > 20 && li + 1 < len {
                rt::bit_or(low_part, rt::bit_shl(rt::arr_get(limbs, li + 1), base_bits - lo))
            } else {
                low_part
            };
        rt::bit_and(combined, 255)
    }
}

/// Encode `|a|` as unsigned little-endian bytes, zero-padded on the right to at least `min_len` bytes.
pub fn to_bytes_le(a: BigInt, min_len: Int) -> String {
    let need = (bit_len(a) + 7) / 8;
    let out_len = if min_len > need { min_len } else { need };
    if out_len <= 0 {
        ""
    } else {
        let buf = rt::buf_new(out_len);
        let mut i = 0;
        while i < out_len {
            rt::buf_push_byte(buf, byte_at_mag(a.limbs, i));
            i = i + 1;
        }
        rt::buf_contents(buf)
    }
}

/// Encode `|a|` as unsigned big-endian bytes, zero-padded on the left to at least `min_len` bytes.
pub fn to_bytes_be(a: BigInt, min_len: Int) -> String {
    let need = (bit_len(a) + 7) / 8;
    let out_len = if min_len > need { min_len } else { need };
    if out_len <= 0 {
        ""
    } else {
        let buf = rt::buf_new(out_len);
        let mut i = out_len - 1;
        while i >= 0 {
            rt::buf_push_byte(buf, byte_at_mag(a.limbs, i));
            i = i - 1;
        }
        rt::buf_contents(buf)
    }
}

// ======================================================================
// Primality Testing (Deterministic Miller-Rabin)
// ======================================================================

fn mr_check_witness(n: BigInt, n_minus_1: BigInt, d: BigInt, r: Int, a_int: Int) -> Bool {
    let a = from_int(a_int);
    match mod_pow(a, d, n) {
        Err(_) => false,
        Ok(x0) => {
            if eq(x0, one()) || eq(x0, n_minus_1) {
                true
            } else {
                let mut x = x0;
                let mut step = 1;
                let mut passed = false;
                while step < r && !passed {
                    match modulo(mul(x, x), n) {
                        Err(_) => { step = r; },
                        Ok(sq) => {
                            x = sq;
                            if eq(x, n_minus_1) {
                                passed = true;
                            }
                        },
                    }
                    step = step + 1;
                }
                passed
            }
        },
    }
}

/// Deterministic Miller-Rabin primality test with bases `[2, 3, 5, 7, 11, 13, 17, 19, 23]`.
pub fn is_probable_prime(n: BigInt) -> Bool {
    let two = from_int(2);
    if cmp(n, two) < 0 {
        false
    } else {
        let bases = rt::arr_of_list([2, 3, 5, 7, 11, 13, 17, 19, 23]);
        let num_bases = rt::arr_length(bases);

        // Quick exact match & trial division against the small prime bases
        let mut i = 0;
        let mut exact_small = false;
        let mut divisible = false;
        while i < num_bases && !exact_small && !divisible {
            let p_int = rt::arr_get(bases, i);
            let p_big = from_int(p_int);
            if eq(n, p_big) {
                exact_small = true;
            } else {
                let (_, rem) = div_rem_small(n.limbs, p_int);
                if rem == 0 {
                    divisible = true;
                }
            }
            i = i + 1;
        }

        if exact_small {
            true
        } else if divisible {
            false
        } else {
            // Write n - 1 = d * 2^r with d odd
            let n_minus_1 = sub(n, one());
            let mut r = 0;
            while bit(n_minus_1, r) == 0 {
                r = r + 1;
            }
            let d = make_bigint(false, shr_mag(n_minus_1.limbs, r));

            let mut j = 0;
            let mut probable = true;
            while j < num_bases && probable {
                let a_int = rt::arr_get(bases, j);
                if !mr_check_witness(n, n_minus_1, d, r, a_int) {
                    probable = false;
                }
                j = j + 1;
            }
            probable
        }
    }
}
