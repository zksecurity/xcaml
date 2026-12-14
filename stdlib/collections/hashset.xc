/// Standard library `std::collections::hashset` — Hash set inspired by
/// Rust `std::collections::HashSet<T>`.

use std::collections::hashmap;
use std::collections::list;

pub type HashSet<T> = {
    map: hashmap::HashMap<T, Unit>,
};

/// Create a new empty hash set.
pub fn new<T>() -> HashSet<T> {
    {
        map: hashmap::new_map(),
    }
}

/// Create a hash set containing all distinct elements from `xs`.
pub fn from_list<T>(xs: List<T>) -> HashSet<T> {
    let s = new();
    list::for_each(xs, (x) => {
        hashmap::insert(s.map, x, ());
    });
    s
}

/// Return all elements of the hash set as a list (in unspecified order).
pub fn to_list<T>(s: HashSet<T>) -> List<T> {
    hashmap::keys(s.map)
}

/// Insert `item` into the set. Returns `true` if the value was newly inserted,
/// or `false` if it was already present.
pub fn insert<T>(s: HashSet<T>, item: T) -> Bool {
    if hashmap::contains(s.map, item) {
        false
    } else {
        hashmap::insert(s.map, item, ());
        true
    }
}

/// Remove `item` from the set. Returns `true` if the value was present.
pub fn remove<T>(s: HashSet<T>, item: T) -> Bool {
    if hashmap::contains(s.map, item) {
        hashmap::remove(s.map, item);
        true
    } else {
        false
    }
}

/// Return `true` if the set contains `item`.
pub fn contains<T>(s: HashSet<T>, item: T) -> Bool {
    hashmap::contains(s.map, item)
}

/// Return the number of elements in the set.
pub fn len<T>(s: HashSet<T>) -> Int {
    hashmap::length(s.map)
}

/// Return `true` if the set contains no elements.
pub fn is_empty<T>(s: HashSet<T>) -> Bool {
    hashmap::length(s.map) == 0
}

/// Return a new set containing all elements present in `a` or `b`.
pub fn union<T>(a: HashSet<T>, b: HashSet<T>) -> HashSet<T> {
    let out = new();
    list::for_each(to_list(a), (x) => {
        hashmap::insert(out.map, x, ());
    });
    list::for_each(to_list(b), (x) => {
        hashmap::insert(out.map, x, ());
    });
    out
}

/// Return a new set containing elements present in both `a` and `b`.
pub fn intersection<T>(a: HashSet<T>, b: HashSet<T>) -> HashSet<T> {
    let out = new();
    let (smaller, other) = if len(a) <= len(b) { (a, b) } else { (b, a) };
    list::for_each(to_list(smaller), (x) => {
        if contains(other, x) {
            hashmap::insert(out.map, x, ());
        }
    });
    out
}

/// Return a new set containing elements present in `a` but not in `b`.
pub fn difference<T>(a: HashSet<T>, b: HashSet<T>) -> HashSet<T> {
    let out = new();
    list::for_each(to_list(a), (x) => {
        if !contains(b, x) {
            hashmap::insert(out.map, x, ());
        }
    });
    out
}

/// Return `true` if every element of `a` is also contained in `b`.
pub fn is_subset<T>(a: HashSet<T>, b: HashSet<T>) -> Bool {
    if len(a) > len(b) {
        false
    } else {
        list::all(to_list(a), (x) => contains(b, x))
    }
}
