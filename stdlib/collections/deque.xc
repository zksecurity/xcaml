/// Standard library `std::collections::deque` — Double-ended queue backed by a
/// growable circular ring buffer, inspired by Rust `std::collections::VecDeque<T>`.

pub type Deque<T> = {
    mut data: Array<Option<T>>,
    mut head: Int,
    mut len: Int,
    mut cap: Int,
};

fn grow<T>(d: Deque<T>) -> Unit {
    let new_cap = if d.cap <= 0 { 4 } else { d.cap * 2 };
    let new_data = rt::arr_make(new_cap, None);
    let mut i = 0;
    while i < d.len {
        let src_idx = (d.head + i) % d.cap;
        rt::arr_set(new_data, i, rt::arr_get(d.data, src_idx));
        i = i + 1;
    }
    d.data = new_data;
    d.head = 0;
    d.cap = new_cap;
}

/// Create a new empty double-ended queue.
pub fn new<T>() -> Deque<T> {
    {
        data: rt::arr_make(0, None),
        head: 0,
        len: 0,
        cap: 0,
    }
}

/// Return the number of elements in the deque.
pub fn len<T>(d: Deque<T>) -> Int {
    d.len
}

/// Return `true` if the deque contains no elements.
pub fn is_empty<T>(d: Deque<T>) -> Bool {
    d.len == 0
}

/// Prepend an element to the front of the deque in amortized O(1) time.
pub fn push_front<T>(d: Deque<T>, item: T) -> Unit {
    if d.len >= d.cap {
        grow(d);
    }
    let new_head = if d.head == 0 { d.cap - 1 } else { d.head - 1 };
    d.head = new_head;
    rt::arr_set(d.data, d.head, Some(item));
    d.len = d.len + 1;
}

/// Append an element to the back of the deque in amortized O(1) time.
pub fn push_back<T>(d: Deque<T>, item: T) -> Unit {
    if d.len >= d.cap {
        grow(d);
    }
    let tail_idx = (d.head + d.len) % d.cap;
    rt::arr_set(d.data, tail_idx, Some(item));
    d.len = d.len + 1;
}

/// Remove the first element and return it, or `None` if empty.
pub fn pop_front<T>(d: Deque<T>) -> Option<T> {
    if d.len == 0 {
        None
    } else {
        let item = rt::arr_get(d.data, d.head);
        rt::arr_set(d.data, d.head, None);
        d.len = d.len - 1;
        if d.len == 0 {
            d.head = 0;
        } else {
            d.head = (d.head + 1) % d.cap;
        }
        item
    }
}

/// Remove the last element and return it, or `None` if empty.
pub fn pop_back<T>(d: Deque<T>) -> Option<T> {
    if d.len == 0 {
        None
    } else {
        let tail_idx = (d.head + d.len - 1) % d.cap;
        let item = rt::arr_get(d.data, tail_idx);
        rt::arr_set(d.data, tail_idx, None);
        d.len = d.len - 1;
        if d.len == 0 {
            d.head = 0;
        }
        item
    }
}

/// Return the front element without removing it, or `None` if empty.
pub fn front<T>(d: Deque<T>) -> Option<T> {
    if d.len == 0 {
        None
    } else {
        rt::arr_get(d.data, d.head)
    }
}

/// Return the back element without removing it, or `None` if empty.
pub fn back<T>(d: Deque<T>) -> Option<T> {
    if d.len == 0 {
        None
    } else {
        let tail_idx = (d.head + d.len - 1) % d.cap;
        rt::arr_get(d.data, tail_idx)
    }
}

/// Return the element at logical index `idx`, or `None` if out of bounds.
pub fn get<T>(d: Deque<T>, idx: Int) -> Option<T> {
    if idx < 0 || idx >= d.len {
        None
    } else {
        rt::arr_get(d.data, (d.head + idx) % d.cap)
    }
}

/// Convert the deque into a list from front to back.
pub fn to_list<T>(d: Deque<T>) -> List<T> {
    let mut acc: List<T> = [];
    let mut i = d.len - 1;
    while i >= 0 {
        let idx = (d.head + i) % d.cap;
        match rt::arr_get(d.data, idx) {
            Some(x) => {
                acc = rt::list_cons(x, acc);
            },
            None => (),
        }
        i = i - 1;
    }
    acc
}
