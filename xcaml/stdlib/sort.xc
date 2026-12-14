// std::sort — Sorting & binary search in pure XCaml (Go `sort` + `slices`)

use std::list;

/// Sort a list using a custom comparison function returning `<0`, `0`, or `>0`.
pub fn sort_by<T>(xs: List<T>, cmp: fn(T, T) -> Int) -> List<T> {
    rt::list_sort(xs, cmp)
}

/// Sort a list of integers in ascending order (Go `sort.Ints`).
pub fn sort_ints(xs: List<Int>) -> List<Int> {
    rt::list_sort(xs, (a, b) => if a < b { -1 } else if a > b { 1 } else { 0 })
}

/// Sort a list of floats in ascending order (Go `sort.Float64s`).
pub fn sort_floats(xs: List<Float>) -> List<Float> {
    rt::list_sort(xs, (a, b) => if a < b { -1 } else if a > b { 1 } else { 0 })
}

/// Sort a list of strings in lexicographic order (Go `sort.Strings`).
pub fn sort_strings(xs: List<String>) -> List<String> {
    rt::list_sort(xs, (a, b) => rt::str_compare(a, b))
}

/// Check if a list is sorted according to `cmp` (Go `slices.IsSortedFunc`).
pub fn is_sorted_by<T>(xs: List<T>, cmp: fn(T, T) -> Int) -> Bool {
    match xs {
        [] => true,
        [_] => true,
        [a, ...rest] => match rest {
            [] => true,
            [b, ..._] => if cmp(a, b) > 0 { false } else { is_sorted_by(rest, cmp) },
        },
    }
}

/// Check if a list of integers is sorted ascending (Go `sort.IntsAreSorted`).
pub fn is_sorted_ints(xs: List<Int>) -> Bool {
    is_sorted_by(xs, (a, b) => if a < b { -1 } else if a > b { 1 } else { 0 })
}

/// Binary search on a sorted list using `cmp(elem, target)` (Go `slices.BinarySearchFunc`).
/// Returns `Ok(index)` if found, or `Err(insertion_index)` where target would be inserted.
pub fn binary_search_by<T>(xs: List<T>, target: T, cmp: fn(T, T) -> Int) -> Result<Int, Int> {
    let arr = rt::arr_of_list(xs);
    let mut lo = 0;
    let mut hi = rt::arr_length(arr);
    let mut found_idx = -1;
    while lo < hi && found_idx < 0 {
        let mid = lo + (hi - lo) / 2;
        let c = cmp(rt::arr_get(arr, mid), target);
        if c == 0 {
            found_idx = mid;
        } else if c < 0 {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    if found_idx >= 0 { Ok(found_idx) } else { Err(lo) }
}

/// Binary search on a sorted list of integers (Go `slices.BinarySearch`).
pub fn binary_search_int(xs: List<Int>, target: Int) -> Result<Int, Int> {
    binary_search_by(xs, target, (a, b) => if a < b { -1 } else if a > b { 1 } else { 0 })
}

/// Binary search on a sorted list of strings.
pub fn binary_search_string(xs: List<String>, target: String) -> Result<Int, Int> {
    binary_search_by(xs, target, (a, b) => rt::str_compare(a, b))
}

/// Reverse a list (Go `slices.Reverse`).
pub fn reverse<T>(xs: List<T>) -> List<T> {
    list::rev(xs)
}

/// Remove consecutive duplicates from a sorted list (Go `slices.Compact`).
pub fn compact<T>(xs: List<T>) -> List<T> {
    list::rev(compact_aux(xs, []))
}

fn compact_aux<T>(xs: List<T>, acc: List<T>) -> List<T> {
    match xs {
        [] => acc,
        [x, ...rest] => match acc {
            [] => compact_aux(rest, [x]),
            [prev, ..._] => {
                if x == prev { compact_aux(rest, acc) }
                else { compact_aux(rest, rt::list_cons(x, acc)) }
            },
        },
    }
}
