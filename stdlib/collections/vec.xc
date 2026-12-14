/// Standard library `std::collections::vec` — Growable contiguous vector
/// inspired by Rust `std::vec::Vec<T>`.

use std::collections::list;

pub type Vec<T> = {
    mut data: Array<Option<T>>,
    mut len: Int,
    mut cap: Int,
};

fn grow<T>(v: Vec<T>) -> Unit {
    let new_cap = if v.cap <= 0 { 4 } else { v.cap * 2 };
    let new_data = rt::arr_make(new_cap, None);
    let mut i = 0;
    while i < v.len {
        rt::arr_set(new_data, i, rt::arr_get(v.data, i));
        i = i + 1;
    }
    v.data = new_data;
    v.cap = new_cap;
}

/// Create a new empty vector with zero initial capacity.
pub fn new<T>() -> Vec<T> {
    with_capacity(0)
}

/// Create a new empty vector with at least the specified capacity.
pub fn with_capacity<T>(cap: Int) -> Vec<T> {
    let c = if cap < 0 { 0 } else { cap };
    {
        data: rt::arr_make(c, None),
        len: 0,
        cap: c,
    }
}

/// Create a vector from a list, preserving element order.
pub fn from_list<T>(xs: List<T>) -> Vec<T> {
    let v = with_capacity(list::length(xs));
    list::for_each(xs, (x) => {
        push(v, x);
    });
    v
}

/// Convert a vector into a list, preserving element order.
pub fn to_list<T>(v: Vec<T>) -> List<T> {
    let mut acc: List<T> = [];
    let mut i = v.len - 1;
    while i >= 0 {
        match rt::arr_get(v.data, i) {
            Some(x) => {
                acc = rt::list_cons(x, acc);
            },
            None => (),
        }
        i = i - 1;
    }
    acc
}

/// Return the number of elements in the vector.
pub fn len<T>(v: Vec<T>) -> Int {
    v.len
}

/// Return `true` if the vector contains no elements.
pub fn is_empty<T>(v: Vec<T>) -> Bool {
    v.len == 0
}

/// Return the number of elements the vector can hold without reallocating.
pub fn capacity<T>(v: Vec<T>) -> Int {
    v.cap
}

/// Append an element to the back of the vector in amortized O(1) time.
pub fn push<T>(v: Vec<T>, item: T) -> Unit {
    if v.len >= v.cap {
        grow(v);
    }
    rt::arr_set(v.data, v.len, Some(item));
    v.len = v.len + 1;
}

/// Remove the last element from the vector and return it, or `None` if empty.
pub fn pop<T>(v: Vec<T>) -> Option<T> {
    if v.len == 0 {
        None
    } else {
        let idx = v.len - 1;
        let item = rt::arr_get(v.data, idx);
        rt::arr_set(v.data, idx, None);
        v.len = idx;
        item
    }
}

/// Return the element at `idx`, or `None` if out of bounds.
pub fn get<T>(v: Vec<T>, idx: Int) -> Option<T> {
    if idx < 0 || idx >= v.len {
        None
    } else {
        rt::arr_get(v.data, idx)
    }
}

/// Replace the element at `idx`, returning an error if out of bounds.
pub fn set<T>(v: Vec<T>, idx: Int, item: T) -> Result<Unit, String> {
    if idx < 0 || idx >= v.len {
        Err("vec::set: index out of bounds")
    } else {
        rt::arr_set(v.data, idx, Some(item));
        Ok(())
    }
}

/// Return the first element of the vector, or `None` if empty.
pub fn first<T>(v: Vec<T>) -> Option<T> {
    get(v, 0)
}

/// Return the last element of the vector, or `None` if empty.
pub fn last<T>(v: Vec<T>) -> Option<T> {
    if v.len == 0 {
        None
    } else {
        get(v, v.len - 1)
    }
}

/// Remove all elements from the vector while keeping its allocated capacity.
pub fn clear<T>(v: Vec<T>) -> Unit {
    let mut i = 0;
    while i < v.len {
        rt::arr_set(v.data, i, None);
        i = i + 1;
    }
    v.len = 0;
}

/// Reverse the elements of the vector in place.
pub fn reverse<T>(v: Vec<T>) -> Unit {
    let mut lo = 0;
    let mut hi = v.len - 1;
    while lo < hi {
        let tmp = rt::arr_get(v.data, lo);
        rt::arr_set(v.data, lo, rt::arr_get(v.data, hi));
        rt::arr_set(v.data, hi, tmp);
        lo = lo + 1;
        hi = hi - 1;
    }
}

/// Return `true` if the vector contains an element equal to `target`.
pub fn contains<T>(v: Vec<T>, target: T) -> Bool {
    let mut found = false;
    let mut i = 0;
    while i < v.len && !found {
        match rt::arr_get(v.data, i) {
            Some(x) => {
                if x == target {
                    found = true;
                }
            },
            None => (),
        }
        i = i + 1;
    }
    found
}

/// Return a new vector containing the results of applying `f` to every element.
pub fn map<A, B>(v: Vec<A>, f: fn(A) -> B) -> Vec<B> {
    let out = with_capacity(v.len);
    let mut i = 0;
    while i < v.len {
        match rt::arr_get(v.data, i) {
            Some(x) => {
                push(out, f(x));
            },
            None => (),
        }
        i = i + 1;
    }
    out
}

/// Return a new vector containing only the elements satisfying `pred`.
pub fn filter<T>(v: Vec<T>, pred: fn(T) -> Bool) -> Vec<T> {
    let out = new();
    let mut i = 0;
    while i < v.len {
        match rt::arr_get(v.data, i) {
            Some(x) => {
                if pred(x) {
                    push(out, x);
                }
            },
            None => (),
        }
        i = i + 1;
    }
    out
}

/// Fold every element into an accumulator starting from `init`.
pub fn fold<T, A>(v: Vec<T>, init: A, f: fn(A, T) -> A) -> A {
    let mut acc = init;
    let mut i = 0;
    while i < v.len {
        match rt::arr_get(v.data, i) {
            Some(x) => {
                acc = f(acc, x);
            },
            None => (),
        }
        i = i + 1;
    }
    acc
}

/// Return a new vector containing elements from `start` (inclusive) to `end_excl` (exclusive),
/// clamped to valid vector bounds.
pub fn slice<T>(v: Vec<T>, start: Int, end_excl: Int) -> Vec<T> {
    let lo = if start < 0 {
        0
    } else if start > v.len {
        v.len
    } else {
        start
    };
    let hi = if end_excl < lo {
        lo
    } else if end_excl > v.len {
        v.len
    } else {
        end_excl
    };
    let out = with_capacity(hi - lo);
    let mut i = lo;
    while i < hi {
        match rt::arr_get(v.data, i) {
            Some(x) => {
                push(out, x);
            },
            None => (),
        }
        i = i + 1;
    }
    out
}

/// Return a new vector with elements sorted according to `cmp` (`<0`, `0`, `>0`).
pub fn sort_by<T>(v: Vec<T>, cmp: fn(T, T) -> Int) -> Vec<T> {
    from_list(rt::list_sort(to_list(v), cmp))
}
