/// Standard library `std::result` — written in pure XCaml.

pub fn is_ok<T, E>(r: Result<T, E>) -> Bool {
    match r {
        Ok(_) => true,
        Err(_) => false,
    }
}

pub fn is_err<T, E>(r: Result<T, E>) -> Bool {
    match r {
        Err(_) => true,
        Ok(_) => false,
    }
}

pub fn unwrap_or<T, E>(r: Result<T, E>, default: T) -> T {
    match r {
        Ok(v) => v,
        Err(_) => default,
    }
}

pub fn unwrap_or_else<T, E>(r: Result<T, E>, f: fn(E) -> T) -> T {
    match r {
        Ok(v) => v,
        Err(e) => f(e),
    }
}

pub fn map<A, B, E>(r: Result<A, E>, f: fn(A) -> B) -> Result<B, E> {
    match r {
        Ok(v) => Ok(f(v)),
        Err(e) => Err(e),
    }
}

pub fn map_err<T, E1, E2>(r: Result<T, E1>, f: fn(E1) -> E2) -> Result<T, E2> {
    match r {
        Ok(v) => Ok(v),
        Err(e) => Err(f(e)),
    }
}

pub fn and_then<A, B, E>(r: Result<A, E>, f: fn(A) -> Result<B, E>) -> Result<B, E> {
    match r {
        Ok(v) => f(v),
        Err(e) => Err(e),
    }
}

pub fn or_else<T, E1, E2>(r: Result<T, E1>, f: fn(E1) -> Result<T, E2>) -> Result<T, E2> {
    match r {
        Ok(v) => Ok(v),
        Err(e) => f(e),
    }
}

pub fn to_option<T, E>(r: Result<T, E>) -> Option<T> {
    match r {
        Ok(v) => Some(v),
        Err(_) => None,
    }
}
