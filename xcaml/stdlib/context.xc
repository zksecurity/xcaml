/// Standard library `std::context` — Go-style cancellation, deadlines, timeouts,
/// and request-scoped key-value propagation across multicore Domains.

pub type CancelError =
    | Canceled
    | DeadlineExceeded;

pub type Context = {
    parent: Option<Context>,
    cancelled: rt::Atomic<Bool>,
    deadline: Option<Int>,
    values: List<(String, String)>,
};

/// Return an empty root context that is never canceled and has no deadline.
pub fn background() -> Context {
    {
        parent: None,
        cancelled: rt::sync_atomic_new(false),
        deadline: None,
        values: [],
    }
}

/// Return an empty placeholder root context (alias of `background`).
pub fn todo() -> Context {
    background()
}

/// Return a child context that can be canceled independently of its parent,
/// and is also canceled when its parent is canceled or expires.
pub fn with_cancel(parent: Context) -> Context {
    {
        parent: Some(parent),
        cancelled: rt::sync_atomic_new(false),
        deadline: parent.deadline,
        values: [],
    }
}

/// Return a child context with an absolute monotonic deadline in milliseconds.
/// If `parent` already has an earlier deadline, the parent's earlier deadline is preserved.
pub fn with_deadline_ms(parent: Context, deadline_ms: Int) -> Context {
    let eff_deadline = match parent.deadline {
        Some(pd) => if pd < deadline_ms { pd } else { deadline_ms },
        None => deadline_ms,
    };
    {
        parent: Some(parent),
        cancelled: rt::sync_atomic_new(false),
        deadline: Some(eff_deadline),
        values: [],
    }
}

/// Return a child context that expires after `timeout_ms` milliseconds from now.
/// If `parent` already has an earlier deadline, the parent's earlier deadline is preserved.
pub fn with_timeout_ms(parent: Context, timeout_ms: Int) -> Context {
    let dl = rt::time_monotonic_ms() + timeout_ms;
    with_deadline_ms(parent, dl)
}

/// Return a child context carrying an immutable string key-value association.
pub fn with_value(parent: Context, key: String, val: String) -> Context {
    {
        parent: Some(parent),
        cancelled: rt::sync_atomic_new(false),
        deadline: parent.deadline,
        values: rt::list_cons((key, val), []),
    }
}

/// Cancel this context (and implicitly any children derived from it).
/// Thread-safe across domains via atomic store.
pub fn cancel(ctx: Context) -> Unit {
    rt::sync_atomic_set(ctx.cancelled, true)
}

/// Return the effective monotonic deadline in milliseconds, if one is set.
pub fn deadline_ms(ctx: Context) -> Option<Int> {
    ctx.deadline
}

fn check_self_err(ctx: Context) -> Option<CancelError> {
    if rt::sync_atomic_get(ctx.cancelled) {
        Some(Canceled)
    } else {
        match ctx.deadline {
            Some(dl) => if rt::time_monotonic_ms() >= dl { Some(DeadlineExceeded) } else { None },
            None => None,
        }
    }
}

/// Return the cancellation reason if this context or any ancestor has been
/// canceled or exceeded its deadline, or `None` if still active.
pub fn err(ctx: Context) -> Option<CancelError> {
    match ctx.parent {
        Some(p) => match err(p) {
            Some(e) => Some(e),
            None => check_self_err(ctx),
        },
        None => check_self_err(ctx),
    }
}

/// Return `true` if the context has been canceled or exceeded its deadline.
pub fn is_done(ctx: Context) -> Bool {
    match err(ctx) {
        Some(_) => true,
        None => false,
    }
}

fn lookup_kv(kvs: List<(String, String)>, key: String) -> Option<String> {
    match kvs {
        [] => None,
        [(k, v), ..rest] => if k == key { Some(v) } else { lookup_kv(rest, key) },
    }
}

/// Look up `key` starting at `ctx` and walking up its parent chain.
pub fn value(ctx: Context, key: String) -> Option<String> {
    match lookup_kv(ctx.values, key) {
        Some(v) => Some(v),
        None => match ctx.parent {
            Some(p) => value(p, key),
            None => None,
        },
    }
}
