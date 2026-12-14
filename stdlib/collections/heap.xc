/// Standard library `std::collections::heap` — Binary priority queue
/// inspired by Rust `std::collections::BinaryHeap<T>` and Go `container/heap`.
///
/// Ordered by a comparator `cmp(a, b)` where `cmp(a, b) < 0` means `a` has
/// higher priority and is popped before `b`.

use std::collections::list;

pub type Heap<T> = {
    cmp: fn(T, T) -> Int,
    mut data: Array<Option<T>>,
    mut len: Int,
    mut cap: Int,
};

fn grow<T>(h: Heap<T>) -> Unit {
    let new_cap = if h.cap <= 0 { 4 } else { h.cap * 2 };
    let new_data = rt::arr_make(new_cap, None);
    let mut i = 0;
    while i < h.len {
        rt::arr_set(new_data, i, rt::arr_get(h.data, i));
        i = i + 1;
    }
    h.data = new_data;
    h.cap = new_cap;
}

fn cmp_slots<T>(h: Heap<T>, i: Int, j: Int) -> Int {
    match (rt::arr_get(h.data, i), rt::arr_get(h.data, j)) {
        (Some(a), Some(b)) => {
            let cmp_fn = h.cmp;
            cmp_fn(a, b)
        },
        _ => 0,
    }
}

fn swap<T>(h: Heap<T>, i: Int, j: Int) -> Unit {
    let tmp = rt::arr_get(h.data, i);
    rt::arr_set(h.data, i, rt::arr_get(h.data, j));
    rt::arr_set(h.data, j, tmp);
}

/// Create a new empty binary heap ordered by `cmp` (`cmp(a, b) < 0` gives `a`
/// higher priority).
pub fn new<T>(cmp: fn(T, T) -> Int) -> Heap<T> {
    {
        cmp: cmp,
        data: rt::arr_make(0, None),
        len: 0,
        cap: 0,
    }
}

/// Create a min-heap of integers (smallest integer popped first).
pub fn min_int_heap() -> Heap<Int> {
    new((a, b) => if a < b { -1 } else if a > b { 1 } else { 0 })
}

/// Create a max-heap of integers (largest integer popped first).
pub fn max_int_heap() -> Heap<Int> {
    new((a, b) => if a > b { -1 } else if a < b { 1 } else { 0 })
}

/// Return the number of elements in the heap.
pub fn len<T>(h: Heap<T>) -> Int {
    h.len
}

/// Return `true` if the heap contains no elements.
pub fn is_empty<T>(h: Heap<T>) -> Bool {
    h.len == 0
}

/// Return the highest-priority element without removing it, or `None` if empty.
pub fn peek<T>(h: Heap<T>) -> Option<T> {
    if h.len == 0 {
        None
    } else {
        rt::arr_get(h.data, 0)
    }
}

/// Insert an element into the heap in O(log n) time.
pub fn push<T>(h: Heap<T>, item: T) -> Unit {
    if h.len >= h.cap {
        grow(h);
    }
    let mut i = h.len;
    rt::arr_set(h.data, i, Some(item));
    h.len = h.len + 1;
    let mut done = false;
    while i > 0 && !done {
        let parent = (i - 1) / 2;
        if cmp_slots(h, i, parent) < 0 {
            swap(h, i, parent);
            i = parent;
        } else {
            done = true;
        }
    }
}

/// Remove and return the highest-priority element in O(log n) time, or `None` if empty.
pub fn pop<T>(h: Heap<T>) -> Option<T> {
    if h.len == 0 {
        None
    } else {
        let top = rt::arr_get(h.data, 0);
        let last_idx = h.len - 1;
        h.len = last_idx;
        if last_idx == 0 {
            rt::arr_set(h.data, 0, None);
        } else {
            rt::arr_set(h.data, 0, rt::arr_get(h.data, last_idx));
            rt::arr_set(h.data, last_idx, None);
            let mut i = 0;
            let mut done = false;
            while !done {
                let left = 2 * i + 1;
                let right = 2 * i + 2;
                let mut best = i;
                if left < h.len && cmp_slots(h, left, best) < 0 {
                    best = left;
                }
                if right < h.len && cmp_slots(h, right, best) < 0 {
                    best = right;
                }
                if best != i {
                    swap(h, i, best);
                    i = best;
                } else {
                    done = true;
                }
            }
        }
        top
    }
}

/// Drain the heap and return all elements as a list in priority order.
pub fn to_sorted_list<T>(h: Heap<T>) -> List<T> {
    let mut acc: List<T> = [];
    let mut done = false;
    while !done {
        match pop(h) {
            Some(x) => {
                acc = rt::list_cons(x, acc);
            },
            None => {
                done = true;
            },
        }
    }
    list::rev(acc)
}
