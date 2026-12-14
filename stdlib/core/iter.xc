/// Standard library `std::core::iter` (`std::iter`) — Rust-style iterator pipeline helpers over `List<T>`.

fn cons<T>(x: T, xs: List<T>) -> List<T> {
    rt::list_cons(x, xs)
}

fn rev_acc<T>(acc: List<T>, xs: List<T>) -> List<T> {
    match xs {
        [] => acc,
        [x, ..tl] => rev_acc(cons(x, acc), tl),
    }
}

fn rev<T>(xs: List<T>) -> List<T> {
    rev_acc([], xs)
}

fn split_at_acc<T>(n: Int, acc: List<T>, xs: List<T>) -> (List<T>, List<T>) {
    if n <= 0 {
        (rev(acc), xs)
    } else {
        match xs {
            [] => (rev(acc), []),
            [x, ..tl] => split_at_acc(n - 1, cons(x, acc), tl),
        }
    }
}

fn chunk_acc<T>(size: Int, acc: List<List<T>>, xs: List<T>) -> List<List<T>> {
    match xs {
        [] => rev(acc),
        _ => match split_at_acc(size, [], xs) {
            (head_chunk, rest) => chunk_acc(size, cons(head_chunk, acc), rest),
        },
    }
}

pub fn chunk<T>(xs: List<T>, size: Int) -> List<List<T>> {
    if size <= 0 {
        []
    } else {
        chunk_acc(size, [], xs)
    }
}

fn take_exact_acc<T>(n: Int, acc: List<T>, xs: List<T>) -> Option<List<T>> {
    if n <= 0 {
        Some(rev(acc))
    } else {
        match xs {
            [] => None,
            [x, ..tl] => take_exact_acc(n - 1, cons(x, acc), tl),
        }
    }
}

fn windows_acc<T>(size: Int, acc: List<List<T>>, xs: List<T>) -> List<List<T>> {
    match take_exact_acc(size, [], xs) {
        None => rev(acc),
        Some(win) => match xs {
            [] => rev(cons(win, acc)),
            [_, ..tl] => windows_acc(size, cons(win, acc), tl),
        },
    }
}

pub fn windows<T>(xs: List<T>, size: Int) -> List<List<T>> {
    if size <= 0 {
        []
    } else {
        windows_acc(size, [], xs)
    }
}

fn partition_acc<T>(xs: List<T>, pred: fn(T) -> Bool, yes: List<T>, no: List<T>) -> (List<T>, List<T>) {
    match xs {
        [] => (rev(yes), rev(no)),
        [x, ..tl] => if pred(x) {
            partition_acc(tl, pred, cons(x, yes), no)
        } else {
            partition_acc(tl, pred, yes, cons(x, no))
        },
    }
}

pub fn partition<T>(xs: List<T>, pred: fn(T) -> Bool) -> (List<T>, List<T>) {
    partition_acc(xs, pred, [], [])
}

fn group_insert_acc<T, K>(
    k: K,
    x: T,
    prefix: List<(K, List<T>)>,
    rest: List<(K, List<T>)>,
) -> Option<List<(K, List<T>)>> {
    match rest {
        [] => None,
        [(gk, items), ..tl] => if gk == k {
            Some(rev_acc(cons((gk, cons(x, items)), tl), prefix))
        } else {
            group_insert_acc(k, x, cons((gk, items), prefix), tl)
        },
    }
}

fn group_by_acc<T, K>(
    xs: List<T>,
    key_fn: fn(T) -> K,
    groups: List<(K, List<T>)>,
) -> List<(K, List<T>)> {
    match xs {
        [] => groups,
        [x, ..tl] => {
            let k = key_fn(x);
            let next_groups = match group_insert_acc(k, x, [], groups) {
                Some(updated) => updated,
                None => cons((k, [x]), groups),
            };
            group_by_acc(tl, key_fn, next_groups)
        },
    }
}

fn finalize_groups<T, K>(
    groups: List<(K, List<T>)>,
    acc: List<(K, List<T>)>,
) -> List<(K, List<T>)> {
    match groups {
        [] => acc,
        [(k, items), ..tl] => finalize_groups(tl, cons((k, rev(items)), acc)),
    }
}

pub fn group_by<T, K>(xs: List<T>, key_fn: fn(T) -> K) -> List<(K, List<T>)> {
    finalize_groups(group_by_acc(xs, key_fn, []), [])
}

fn zip_with_acc<A, B, C>(acc: List<C>, xs: List<A>, ys: List<B>, f: fn(A, B) -> C) -> List<C> {
    match (xs, ys) {
        ([a, ..ta], [b, ..tb]) => zip_with_acc(cons(f(a, b), acc), ta, tb, f),
        _ => rev(acc),
    }
}

pub fn zip_with<A, B, C>(xs: List<A>, ys: List<B>, f: fn(A, B) -> C) -> List<C> {
    zip_with_acc([], xs, ys, f)
}

fn unzip_acc<A, B>(pairs: List<(A, B)>, as_acc: List<A>, bs_acc: List<B>) -> (List<A>, List<B>) {
    match pairs {
        [] => (rev(as_acc), rev(bs_acc)),
        [(a, b), ..tl] => unzip_acc(tl, cons(a, as_acc), cons(b, bs_acc)),
    }
}

pub fn unzip<A, B>(pairs: List<(A, B)>) -> (List<A>, List<B>) {
    unzip_acc(pairs, [], [])
}

pub fn find_map<A, B>(xs: List<A>, f: fn(A) -> Option<B>) -> Option<B> {
    match xs {
        [] => None,
        [x, ..tl] => match f(x) {
            Some(v) => Some(v),
            None => find_map(tl, f),
        },
    }
}

fn filter_map_acc<A, B>(acc: List<B>, xs: List<A>, f: fn(A) -> Option<B>) -> List<B> {
    match xs {
        [] => rev(acc),
        [x, ..tl] => match f(x) {
            Some(v) => filter_map_acc(cons(v, acc), tl, f),
            None => filter_map_acc(acc, tl, f),
        },
    }
}

pub fn filter_map<A, B>(xs: List<A>, f: fn(A) -> Option<B>) -> List<B> {
    filter_map_acc([], xs, f)
}

fn position_acc<T>(idx: Int, xs: List<T>, pred: fn(T) -> Bool) -> Option<Int> {
    match xs {
        [] => None,
        [x, ..tl] => if pred(x) {
            Some(idx)
        } else {
            position_acc(idx + 1, tl, pred)
        },
    }
}

pub fn position<T>(xs: List<T>, pred: fn(T) -> Bool) -> Option<Int> {
    position_acc(0, xs, pred)
}

fn take_while_acc<T>(acc: List<T>, xs: List<T>, pred: fn(T) -> Bool) -> List<T> {
    match xs {
        [] => rev(acc),
        [x, ..tl] => if pred(x) {
            take_while_acc(cons(x, acc), tl, pred)
        } else {
            rev(acc)
        },
    }
}

pub fn take_while<T>(xs: List<T>, pred: fn(T) -> Bool) -> List<T> {
    take_while_acc([], xs, pred)
}

pub fn skip_while<T>(xs: List<T>, pred: fn(T) -> Bool) -> List<T> {
    match xs {
        [] => [],
        [x, ..tl] => if pred(x) {
            skip_while(tl, pred)
        } else {
            xs
        },
    }
}

fn min_by_acc<T>(best: T, xs: List<T>, cmp: fn(T, T) -> Int) -> T {
    match xs {
        [] => best,
        [x, ..tl] => if cmp(x, best) < 0 {
            min_by_acc(x, tl, cmp)
        } else {
            min_by_acc(best, tl, cmp)
        },
    }
}

pub fn min_by<T>(xs: List<T>, cmp: fn(T, T) -> Int) -> Option<T> {
    match xs {
        [] => None,
        [x, ..tl] => Some(min_by_acc(x, tl, cmp)),
    }
}

fn max_by_acc<T>(best: T, xs: List<T>, cmp: fn(T, T) -> Int) -> T {
    match xs {
        [] => best,
        [x, ..tl] => if cmp(x, best) >= 0 {
            max_by_acc(x, tl, cmp)
        } else {
            max_by_acc(best, tl, cmp)
        },
    }
}

pub fn max_by<T>(xs: List<T>, cmp: fn(T, T) -> Int) -> Option<T> {
    match xs {
        [] => None,
        [x, ..tl] => Some(max_by_acc(x, tl, cmp)),
    }
}

fn scan_acc<T, S, B>(state: S, acc: List<B>, xs: List<T>, f: fn(S, T) -> (S, B)) -> List<B> {
    match xs {
        [] => rev(acc),
        [x, ..tl] => match f(state, x) {
            (next_state, out) => scan_acc(next_state, cons(out, acc), tl, f),
        },
    }
}

pub fn scan<T, S, B>(xs: List<T>, init: S, f: fn(S, T) -> (S, B)) -> List<B> {
    scan_acc(init, [], xs, f)
}

fn intersperse_acc<T>(acc: List<T>, xs: List<T>, sep: T) -> List<T> {
    match xs {
        [] => rev(acc),
        [x, ..tl] => intersperse_acc(cons(x, cons(sep, acc)), tl, sep),
    }
}

pub fn intersperse<T>(xs: List<T>, sep: T) -> List<T> {
    match xs {
        [] => [],
        [x, ..tl] => intersperse_acc([x], tl, sep),
    }
}

fn count_where_acc<T>(n: Int, xs: List<T>, pred: fn(T) -> Bool) -> Int {
    match xs {
        [] => n,
        [x, ..tl] => if pred(x) {
            count_where_acc(n + 1, tl, pred)
        } else {
            count_where_acc(n, tl, pred)
        },
    }
}

pub fn count_where<T>(xs: List<T>, pred: fn(T) -> Bool) -> Int {
    count_where_acc(0, xs, pred)
}

fn drop_n<T>(xs: List<T>, n: Int) -> List<T> {
    if n <= 0 {
        xs
    } else {
        match xs {
            [] => [],
            [_, ..tl] => drop_n(tl, n - 1),
        }
    }
}

fn step_by_acc<T>(step: Int, acc: List<T>, xs: List<T>) -> List<T> {
    match xs {
        [] => rev(acc),
        [x, ..tl] => step_by_acc(step, cons(x, acc), drop_n(tl, step - 1)),
    }
}

pub fn step_by<T>(xs: List<T>, step: Int) -> List<T> {
    if step <= 0 {
        []
    } else {
        step_by_acc(step, [], xs)
    }
}

pub fn chain<T>(a: List<T>, b: List<T>) -> List<T> {
    rev_acc(b, rev(a))
}

fn flatten_acc<T>(acc: List<T>, xss: List<List<T>>) -> List<T> {
    match xss {
        [] => rev(acc),
        [xs, ..tl] => flatten_acc(rev_acc(acc, xs), tl),
    }
}

pub fn flatten<T>(xss: List<List<T>>) -> List<T> {
    flatten_acc([], xss)
}
