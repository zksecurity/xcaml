/// Standard library `std::option` — written in pure XCaml.

pub fn is_some<T>(o: Option<T>) -> Bool {
    match o {
        Some(_) => true,
        None => false,
    }
}

pub fn is_none<T>(o: Option<T>) -> Bool {
    match o {
        None => true,
        Some(_) => false,
    }
}

pub fn unwrap_or<T>(o: Option<T>, default: T) -> T {
    match o {
        Some(v) => v,
        None => default,
    }
}

pub fn unwrap_or_else<T>(o: Option<T>, f: fn() -> T) -> T {
    match o {
        Some(v) => v,
        None => f(),
    }
}

pub fn map<A, B>(o: Option<A>, f: fn(A) -> B) -> Option<B> {
    match o {
        Some(v) => Some(f(v)),
        None => None,
    }
}

pub fn and_then<A, B>(o: Option<A>, f: fn(A) -> Option<B>) -> Option<B> {
    match o {
        Some(v) => f(v),
        None => None,
    }
}

pub fn filter<T>(o: Option<T>, pred: fn(T) -> Bool) -> Option<T> {
    match o {
        Some(v) if pred(v) => Some(v),
        _ => None,
    }
}

pub fn or_else<T>(o: Option<T>, fallback: fn() -> Option<T>) -> Option<T> {
    match o {
        Some(v) => Some(v),
        None => fallback(),
    }
}

pub fn to_result<T, E>(o: Option<T>, err: E) -> Result<T, E> {
    match o {
        Some(v) => Ok(v),
        None => Err(err),
    }
}

pub fn map_or<T, U>(opt: Option<T>, default: U, f: fn(T) -> U) -> U {
    match opt {
        Some(v) => f(v),
        None => default,
    }
}

pub fn map_or_else<T, U>(opt: Option<T>, default_fn: fn() -> U, f: fn(T) -> U) -> U {
    match opt {
        Some(v) => f(v),
        None => default_fn(),
    }
}

pub fn ok_or<T, E>(opt: Option<T>, err: E) -> Result<T, E> {
    to_result(opt, err)
}

pub fn ok_or_else<T, E>(opt: Option<T>, err_fn: fn() -> E) -> Result<T, E> {
    match opt {
        Some(v) => Ok(v),
        None => Err(err_fn()),
    }
}

pub fn zip<A, B>(a: Option<A>, b: Option<B>) -> Option<(A, B)> {
    match (a, b) {
        (Some(x), Some(y)) => Some((x, y)),
        _ => None,
    }
}

pub fn flatten<T>(opt: Option<Option<T>>) -> Option<T> {
    match opt {
        Some(inner) => inner,
        None => None,
    }
}

pub fn xor<T>(a: Option<T>, b: Option<T>) -> Option<T> {
    match (a, b) {
        (Some(x), None) => Some(x),
        (None, Some(y)) => Some(y),
        _ => None,
    }
}
