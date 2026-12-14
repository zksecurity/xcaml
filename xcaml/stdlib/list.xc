/// Standard library `std::list` — written in pure XCaml.

pub fn cons<T>(x: T, xs: List<T>) -> List<T> {
    rt::list_cons(x, xs)
}

pub fn is_empty<T>(xs: List<T>) -> Bool {
    match xs {
        [] => true,
        _ => false,
    }
}

pub fn head<T>(xs: List<T>) -> Option<T> {
    match xs {
        [] => None,
        [x, .._] => Some(x),
    }
}

pub fn tail<T>(xs: List<T>) -> Option<List<T>> {
    match xs {
        [] => None,
        [_, ..tl] => Some(tl),
    }
}

fn len_acc<T>(acc: Int, xs: List<T>) -> Int {
    match xs {
        [] => acc,
        [_, ..tl] => len_acc(acc + 1, tl),
    }
}

pub fn length<T>(xs: List<T>) -> Int {
    len_acc(0, xs)
}

fn rev_acc<T>(acc: List<T>, xs: List<T>) -> List<T> {
    match xs {
        [] => acc,
        [x, ..tl] => rev_acc(cons(x, acc), tl),
    }
}

pub fn rev<T>(xs: List<T>) -> List<T> {
    rev_acc([], xs)
}

pub fn append<T>(a: List<T>, b: List<T>) -> List<T> {
    rev_acc(b, rev(a))
}

pub fn fold<T, A>(xs: List<T>, init: A, f: fn(A, T) -> A) -> A {
    match xs {
        [] => init,
        [x, ..tl] => fold(tl, f(init, x), f),
    }
}

pub fn map<A, B>(xs: List<A>, f: fn(A) -> B) -> List<B> {
    rev(fold(xs, [], (acc, x) => cons(f(x), acc)))
}

pub fn filter<T>(xs: List<T>, pred: fn(T) -> Bool) -> List<T> {
    rev(fold(xs, [], (acc, x) => if pred(x) { cons(x, acc) } else { acc }))
}

pub fn concat<T>(xss: List<List<T>>) -> List<T> {
    rev(fold(xss, [], (acc, xs) => rev_acc(acc, xs)))
}

pub fn flat_map<A, B>(xs: List<A>, f: fn(A) -> List<B>) -> List<B> {
    concat(map(xs, f))
}

pub fn for_each<T>(xs: List<T>, f: fn(T) -> Unit) -> Unit {
    match xs {
        [] => (),
        [x, ..tl] => {
            f(x);
            for_each(tl, f)
        },
    }
}

pub fn find<T>(xs: List<T>, pred: fn(T) -> Bool) -> Option<T> {
    match xs {
        [] => None,
        [x, ..tl] => if pred(x) { Some(x) } else { find(tl, pred) },
    }
}

pub fn any<T>(xs: List<T>, pred: fn(T) -> Bool) -> Bool {
    match find(xs, pred) {
        Some(_) => true,
        None => false,
    }
}

pub fn all<T>(xs: List<T>, pred: fn(T) -> Bool) -> Bool {
    !any(xs, (x) => !pred(x))
}

pub fn contains<T>(xs: List<T>, target: T) -> Bool {
    any(xs, (x) => x == target)
}

pub fn nth<T>(xs: List<T>, index: Int) -> Option<T> {
    if index < 0 {
        None
    } else {
        match xs {
            [] => None,
            [x, ..tl] => if index == 0 { Some(x) } else { nth(tl, index - 1) },
        }
    }
}

fn take_acc<T>(n: Int, acc: List<T>, xs: List<T>) -> List<T> {
    if n <= 0 {
        rev(acc)
    } else {
        match xs {
            [] => rev(acc),
            [x, ..tl] => take_acc(n - 1, cons(x, acc), tl),
        }
    }
}

pub fn take<T>(xs: List<T>, n: Int) -> List<T> {
    take_acc(n, [], xs)
}

pub fn drop<T>(xs: List<T>, n: Int) -> List<T> {
    if n <= 0 {
        xs
    } else {
        match xs {
            [] => [],
            [_, ..tl] => drop(tl, n - 1),
        }
    }
}

fn zip_acc<A, B>(acc: List<(A, B)>, xs: List<A>, ys: List<B>) -> List<(A, B)> {
    match (xs, ys) {
        ([a, ..ta], [b, ..tb]) => zip_acc(cons((a, b), acc), ta, tb),
        _ => rev(acc),
    }
}

pub fn zip<A, B>(xs: List<A>, ys: List<B>) -> List<(A, B)> {
    zip_acc([], xs, ys)
}

fn enum_acc<T>(i: Int, acc: List<(Int, T)>, xs: List<T>) -> List<(Int, T)> {
    match xs {
        [] => rev(acc),
        [x, ..tl] => enum_acc(i + 1, cons((i, x), acc), tl),
    }
}

pub fn enumerate<T>(xs: List<T>) -> List<(Int, T)> {
    enum_acc(0, [], xs)
}

fn range_acc(lo: Int, cur: Int, acc: List<Int>) -> List<Int> {
    if cur < lo {
        acc
    } else {
        range_acc(lo, cur - 1, cons(cur, acc))
    }
}

pub fn range(lo: Int, hi: Int) -> List<Int> {
    range_acc(lo, hi - 1, [])
}

pub fn sum(xs: List<Int>) -> Int {
    fold(xs, 0, (acc, x) => acc + x)
}

pub fn sort<T>(xs: List<T>, cmp: fn(T, T) -> Int) -> List<T> {
    rt::list_sort(xs, cmp)
}

pub fn dedup<T>(xs: List<T>) -> List<T> {
    rev(fold(xs, [], (acc, x) => if contains(acc, x) { acc } else { cons(x, acc) }))
}
