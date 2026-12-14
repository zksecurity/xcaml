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

pub fn map_or<T, E, U>(res: Result<T, E>, default: U, f: fn(T) -> U) -> U {
    match res {
        Ok(v) => f(v),
        Err(_) => default,
    }
}

pub fn map_or_else<T, E, U>(res: Result<T, E>, err_fn: fn(E) -> U, ok_fn: fn(T) -> U) -> U {
    match res {
        Ok(v) => ok_fn(v),
        Err(e) => err_fn(e),
    }
}

pub fn flatten<T, E>(res: Result<Result<T, E>, E>) -> Result<T, E> {
    match res {
        Ok(inner) => inner,
        Err(e) => Err(e),
    }
}

pub fn ok<T, E>(res: Result<T, E>) -> Option<T> {
    to_option(res)
}

pub fn err<T, E>(res: Result<T, E>) -> Option<E> {
    match res {
        Ok(_) => None,
        Err(e) => Some(e),
    }
}

pub fn transpose<T, E>(res: Result<Option<T>, E>) -> Option<Result<T, E>> {
    match res {
        Ok(Some(v)) => Some(Ok(v)),
        Ok(None) => None,
        Err(e) => Some(Err(e)),
    }
}
