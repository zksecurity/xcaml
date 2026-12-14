/// Standard library `std::math` — written in XCaml.

pub let pi: Float = 3.141592653589793;
pub let e: Float = 2.718281828459045;

pub fn abs(n: Int) -> Int {
    if n < 0 { -n } else { n }
}

pub fn min<T>(a: T, b: T) -> T {
    if a < b { a } else { b }
}

pub fn max<T>(a: T, b: T) -> T {
    if a > b { a } else { b }
}

pub fn clamp<T>(v: T, lo: T, hi: T) -> T {
    max(lo, min(hi, v))
}

fn pow_acc(acc: Int, base: Int, exp: Int) -> Int {
    if exp <= 0 {
        acc
    } else if exp % 2 == 0 {
        pow_acc(acc, base * base, exp / 2)
    } else {
        pow_acc(acc * base, base, exp - 1)
    }
}

pub fn pow(base: Int, exp: Int) -> Int {
    pow_acc(1, base, exp)
}

pub fn gcd(a: Int, b: Int) -> Int {
    let x = abs(a);
    let y = abs(b);
    if y == 0 { x } else { gcd(y, x % y) }
}

pub fn lcm(a: Int, b: Int) -> Int {
    if a == 0 || b == 0 { 0 } else { abs(a / gcd(a, b) * b) }
}

pub fn is_even(n: Int) -> Bool {
    n % 2 == 0
}

pub fn is_odd(n: Int) -> Bool {
    n % 2 != 0
}

pub fn sqrt(x: Float) -> Float { rt::math_sqrt(x) }
pub fn floor(x: Float) -> Float { rt::math_floor(x) }
pub fn ceil(x: Float) -> Float { rt::math_ceil(x) }
pub fn sin(x: Float) -> Float { rt::math_sin(x) }
pub fn cos(x: Float) -> Float { rt::math_cos(x) }
pub fn log(x: Float) -> Float { rt::math_log(x) }
pub fn exp(x: Float) -> Float { rt::math_exp(x) }
