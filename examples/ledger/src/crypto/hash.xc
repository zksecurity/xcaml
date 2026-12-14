// Simple deterministic FNV-1a-style hash helper (demonstrates nested modules & recursion).

fn mix(acc: Int, n: Int) -> Int {
    if n <= 0 {
        acc
    } else {
        mix((acc * 31 + n) % 1000003, n - 1)
    }
}

pub fn fingerprint(seed: Int, length: Int) -> Int {
    mix(seed, length)
}

pub fn verify_tag(expected: Int, actual: Int) -> Bool {
    expected == actual
}
