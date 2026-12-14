// std::rand — Fast deterministic PRNG in pure XCaml (Go `math/rand/v2`)
// Uses SplitMix64 seeding + XorShift64* generator.

use std::list;

pub type Rng = {
    mut state: UInt64,
};

fn splitmix64(x: UInt64) -> UInt64 {
    let mut z = x + 0x9e3779b97f4a7c15u64;
    z = rt::u64_xor(z, rt::u64_shr(z, 30)) * 0xbf58476d1ce4e5b9u64;
    z = rt::u64_xor(z, rt::u64_shr(z, 27)) * 0x94d049bb133111ebu64;
    rt::u64_xor(z, rt::u64_shr(z, 31))
}

/// Create a deterministic PRNG from a 64-bit integer seed.
pub fn new_rng(seed: Int) -> Rng {
    let s = splitmix64(rt::u64_of_int(seed));
    let safe = if s == 0u64 { 0x9e3779b97f4a7c15u64 } else { s };
    { state: safe }
}

/// Create a PRNG seeded from the current wall-clock time.
pub fn from_time() -> Rng {
    new_rng(rt::time_unix_millis())
}

/// Next unsigned 64-bit random integer (XorShift64*).
pub fn next_u64(r: Rng) -> UInt64 {
    let mut x = r.state;
    x = rt::u64_xor(x, rt::u64_shr(x, 12));
    x = rt::u64_xor(x, rt::u64_shl(x, 25));
    x = rt::u64_xor(x, rt::u64_shr(x, 27));
    r.state = x;
    x * 0x2545f4914f6cdd1du64
}

/// Non-negative random integer in [0, bound).
pub fn next_int_n(r: Rng, bound: Int) -> Int {
    if bound <= 1 { 0 }
    else {
        let u = next_u64(r);
        let b = rt::u64_of_int(bound);
        let rem = u % b;
        rt::u64_to_int(rem)
    }
}

/// Random integer in [lo, hi) (inclusive lo, exclusive hi).
pub fn int_range(r: Rng, lo: Int, hi: Int) -> Int {
    if hi <= lo { lo }
    else { lo + next_int_n(r, hi - lo) }
}

/// Uniform random Float in [0.0, 1.0).
pub fn next_float(r: Rng) -> Float {
    let u = rt::u64_shr(next_u64(r), 11);
    let max53 = 9007199254740992.0; // 2^53
    int_to_float(rt::u64_to_int(u)) / max53
}

/// Random Bool with 50/50 probability.
pub fn next_bool(r: Rng) -> Bool {
    rt::u64_and(next_u64(r), 1u64) == 1u64
}

/// Fisher–Yates shuffle returning a new randomly shuffled list.
pub fn shuffle<T>(r: Rng, xs: List<T>) -> List<T> {
    let arr = rt::arr_of_list(xs);
    let n = rt::arr_length(arr);
    let mut i = n - 1;
    while i > 0 {
        let j = next_int_n(r, i + 1);
        let tmp = rt::arr_get(arr, i);
        rt::arr_set(arr, i, rt::arr_get(arr, j));
        rt::arr_set(arr, j, tmp);
        i = i - 1;
    }
    rt::arr_to_list(arr)
}

/// Pick one random element from a list, or None if empty.
pub fn choose<T>(r: Rng, xs: List<T>) -> Option<T> {
    let n = list::length(xs);
    if n == 0 { None }
    else { list::nth(xs, next_int_n(r, n)) }
}
