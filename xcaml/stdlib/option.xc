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
