/// Standard library `std::collections::numarray` — Rust-safe bounds-checked API
/// over OCaml's zero-box contiguous native `Bigarray.Array1` numeric arrays.
///
/// Elements are stored unboxed in contiguous native memory (`uint32`, `uint64`,
/// `int64`, `float64`) with zero per-element heap allocation.

pub type U32Array = rt::U32Array;
pub type U64Array = rt::U64Array;
pub type I64Array = rt::I64Array;
pub type F64Array = rt::F64Array;

fn list_len<T>(acc: Int, xs: List<T>) -> Int {
    match xs {
        [] => acc,
        [_, ..tl] => list_len(acc + 1, tl),
    }
}

// =========================================================================
// U32Array (contiguous unboxed UInt32 array)
// =========================================================================

pub fn u32_make(n: Int, init: UInt32) -> U32Array {
    rt::u32arr_make(n, init)
}

fn fill_u32(a: U32Array, i: Int, xs: List<UInt32>) -> Unit {
    match xs {
        [] => (),
        [x, ..tl] => {
            rt::u32arr_set(a, i, x);
            fill_u32(a, i + 1, tl)
        },
    }
}

pub fn u32_of_list(xs: List<UInt32>) -> U32Array {
    let n = list_len(0, xs);
    let a = rt::u32arr_make(n, 0u32);
    fill_u32(a, 0, xs);
    a
}

pub fn u32_to_list(a: U32Array) -> List<UInt32> {
    let mut i = rt::u32arr_len(a) - 1;
    let mut acc: List<UInt32> = [];
    while i >= 0 {
        acc = rt::list_cons(rt::u32arr_get(a, i), acc);
        i = i - 1;
    }
    acc
}

pub fn u32_len(a: U32Array) -> Int {
    rt::u32arr_len(a)
}

pub fn u32_get(a: U32Array, i: Int) -> Option<UInt32> {
    if i < 0 || i >= rt::u32arr_len(a) {
        None
    } else {
        Some(rt::u32arr_get(a, i))
    }
}

pub fn u32_get_unchecked(a: U32Array, i: Int) -> UInt32 {
    rt::u32arr_get(a, i)
}

pub fn u32_set(a: U32Array, i: Int, v: UInt32) -> Result<Unit, String> {
    if i < 0 || i >= rt::u32arr_len(a) {
        Err("numarray::u32_set: index out of bounds: " ++ int_to_string(i))
    } else {
        rt::u32arr_set(a, i, v);
        Ok(())
    }
}

pub fn u32_set_unchecked(a: U32Array, i: Int, v: UInt32) -> Unit {
    rt::u32arr_set(a, i, v)
}

// =========================================================================
// U64Array (contiguous unboxed UInt64 array)
// =========================================================================

pub fn u64_make(n: Int, init: UInt64) -> U64Array {
    rt::u64arr_make(n, init)
}

fn fill_u64(a: U64Array, i: Int, xs: List<UInt64>) -> Unit {
    match xs {
        [] => (),
        [x, ..tl] => {
            rt::u64arr_set(a, i, x);
            fill_u64(a, i + 1, tl)
        },
    }
}

pub fn u64_of_list(xs: List<UInt64>) -> U64Array {
    let n = list_len(0, xs);
    let a = rt::u64arr_make(n, 0u64);
    fill_u64(a, 0, xs);
    a
}

pub fn u64_to_list(a: U64Array) -> List<UInt64> {
    let mut i = rt::u64arr_len(a) - 1;
    let mut acc: List<UInt64> = [];
    while i >= 0 {
        acc = rt::list_cons(rt::u64arr_get(a, i), acc);
        i = i - 1;
    }
    acc
}

pub fn u64_len(a: U64Array) -> Int {
    rt::u64arr_len(a)
}

pub fn u64_get(a: U64Array, i: Int) -> Option<UInt64> {
    if i < 0 || i >= rt::u64arr_len(a) {
        None
    } else {
        Some(rt::u64arr_get(a, i))
    }
}

pub fn u64_get_unchecked(a: U64Array, i: Int) -> UInt64 {
    rt::u64arr_get(a, i)
}

pub fn u64_set(a: U64Array, i: Int, v: UInt64) -> Result<Unit, String> {
    if i < 0 || i >= rt::u64arr_len(a) {
        Err("numarray::u64_set: index out of bounds: " ++ int_to_string(i))
    } else {
        rt::u64arr_set(a, i, v);
        Ok(())
    }
}

pub fn u64_set_unchecked(a: U64Array, i: Int, v: UInt64) -> Unit {
    rt::u64arr_set(a, i, v)
}

// =========================================================================
// I64Array (contiguous unboxed Int64 array)
// =========================================================================

pub fn i64_make(n: Int, init: Int64) -> I64Array {
    rt::i64arr_make(n, init)
}

fn fill_i64(a: I64Array, i: Int, xs: List<Int64>) -> Unit {
    match xs {
        [] => (),
        [x, ..tl] => {
            rt::i64arr_set(a, i, x);
            fill_i64(a, i + 1, tl)
        },
    }
}

pub fn i64_of_list(xs: List<Int64>) -> I64Array {
    let n = list_len(0, xs);
    let a = rt::i64arr_make(n, 0i64);
    fill_i64(a, 0, xs);
    a
}

pub fn i64_to_list(a: I64Array) -> List<Int64> {
    let mut i = rt::i64arr_len(a) - 1;
    let mut acc: List<Int64> = [];
    while i >= 0 {
        acc = rt::list_cons(rt::i64arr_get(a, i), acc);
        i = i - 1;
    }
    acc
}

pub fn i64_len(a: I64Array) -> Int {
    rt::i64arr_len(a)
}

pub fn i64_get(a: I64Array, i: Int) -> Option<Int64> {
    if i < 0 || i >= rt::i64arr_len(a) {
        None
    } else {
        Some(rt::i64arr_get(a, i))
    }
}

pub fn i64_get_unchecked(a: I64Array, i: Int) -> Int64 {
    rt::i64arr_get(a, i)
}

pub fn i64_set(a: I64Array, i: Int, v: Int64) -> Result<Unit, String> {
    if i < 0 || i >= rt::i64arr_len(a) {
        Err("numarray::i64_set: index out of bounds: " ++ int_to_string(i))
    } else {
        rt::i64arr_set(a, i, v);
        Ok(())
    }
}

pub fn i64_set_unchecked(a: I64Array, i: Int, v: Int64) -> Unit {
    rt::i64arr_set(a, i, v)
}

// =========================================================================
// F64Array (contiguous unboxed Float64 array)
// =========================================================================

pub fn f64_make(n: Int, init: Float) -> F64Array {
    rt::f64arr_make(n, init)
}

fn fill_f64(a: F64Array, i: Int, xs: List<Float>) -> Unit {
    match xs {
        [] => (),
        [x, ..tl] => {
            rt::f64arr_set(a, i, x);
            fill_f64(a, i + 1, tl)
        },
    }
}

pub fn f64_of_list(xs: List<Float>) -> F64Array {
    let n = list_len(0, xs);
    let a = rt::f64arr_make(n, 0.0);
    fill_f64(a, 0, xs);
    a
}

pub fn f64_to_list(a: F64Array) -> List<Float> {
    let mut i = rt::f64arr_len(a) - 1;
    let mut acc: List<Float> = [];
    while i >= 0 {
        acc = rt::list_cons(rt::f64arr_get(a, i), acc);
        i = i - 1;
    }
    acc
}

pub fn f64_len(a: F64Array) -> Int {
    rt::f64arr_len(a)
}

pub fn f64_get(a: F64Array, i: Int) -> Option<Float> {
    if i < 0 || i >= rt::f64arr_len(a) {
        None
    } else {
        Some(rt::f64arr_get(a, i))
    }
}

pub fn f64_get_unchecked(a: F64Array, i: Int) -> Float {
    rt::f64arr_get(a, i)
}

pub fn f64_set(a: F64Array, i: Int, v: Float) -> Result<Unit, String> {
    if i < 0 || i >= rt::f64arr_len(a) {
        Err("numarray::f64_set: index out of bounds: " ++ int_to_string(i))
    } else {
        rt::f64arr_set(a, i, v);
        Ok(())
    }
}

pub fn f64_set_unchecked(a: F64Array, i: Int, v: Float) -> Unit {
    rt::f64arr_set(a, i, v)
}
