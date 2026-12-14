/// Standard library `std::sync` — OCaml 5.5 multicore Domains, Atomics, Mutexes,
/// WaitGroup, Once, and RwLock synchronization primitives.

pub type Domain<T> = rt::Domain<T>;
pub type Atomic<T> = rt::Atomic<T>;
pub type Mutex = rt::Mutex;

pub fn spawn<T>(f: fn() -> T) -> Domain<T> { rt::sync_spawn(f) }
pub fn join<T>(d: Domain<T>) -> T { rt::sync_join(d) }
pub fn recommended_domain_count() -> Int { rt::sync_domain_count() }

pub fn atomic_new<T>(v: T) -> Atomic<T> { rt::sync_atomic_new(v) }
pub fn atomic_get<T>(a: Atomic<T>) -> T { rt::sync_atomic_get(a) }
pub fn atomic_set<T>(a: Atomic<T>, v: T) -> Unit { rt::sync_atomic_set(a, v) }
pub fn atomic_fetch_add(a: Atomic<Int>, delta: Int) -> Int { rt::sync_atomic_fetch_add(a, delta) }

pub fn mutex_new() -> Mutex { rt::sync_mutex_new() }
pub fn mutex_protect<T>(m: Mutex, f: fn() -> T) -> T { rt::sync_mutex_protect(m, f) }

// =========================================================================
// WaitGroup (Go `sync.WaitGroup`)
// =========================================================================

pub type WaitGroup = {
    mu: rt::Mutex,
    cond: rt::Cond,
    mut counter: Int,
};

/// Create a new `WaitGroup` with an initial counter of `0`.
pub fn wg_new() -> WaitGroup {
    {
        mu: rt::sync_mutex_new(),
        cond: rt::sync_cond_new(),
        counter: 0,
    }
}

/// Add `delta` (which may be negative) to the `WaitGroup` counter.
/// When the counter reaches `0`, all domains blocked in `wg_wait` are woken.
/// Panics if the counter becomes negative.
pub fn wg_add(wg: WaitGroup, delta: Int) -> Unit {
    rt::sync_mutex_protect(wg.mu, () => {
        let next = wg.counter + delta;
        if next < 0 {
            panic("WaitGroup: negative counter");
        }
        wg.counter = next;
        if next == 0 {
            rt::sync_cond_broadcast(wg.cond);
        }
    })
}

/// Decrement the `WaitGroup` counter by `1`.
pub fn wg_done(wg: WaitGroup) -> Unit {
    wg_add(wg, -1)
}

/// Block until the `WaitGroup` counter reaches `0`.
pub fn wg_wait(wg: WaitGroup) -> Unit {
    rt::sync_mutex_protect(wg.mu, () => {
        while wg.counter > 0 {
            rt::sync_cond_wait(wg.cond, wg.mu);
        }
    })
}

// =========================================================================
// Once (Go `sync.Once` / Rust `std::sync::Once`)
// =========================================================================

pub type Once = {
    mu: rt::Mutex,
    mut done: Bool,
};

/// Create a new `Once` initialization cell.
pub fn once_new() -> Once {
    {
        mu: rt::sync_mutex_new(),
        done: false,
    }
}

/// Execute `f` at most once across all domains. Concurrent callers wait
/// until the first invocation of `f` completes.
pub fn once_call(o: Once, f: fn() -> Unit) -> Unit {
    rt::sync_mutex_protect(o.mu, () => {
        if !o.done {
            f();
            o.done = true;
        }
    })
}

/// Return `true` if `once_call` has completed execution.
pub fn once_is_completed(o: Once) -> Bool {
    rt::sync_mutex_protect(o.mu, () => o.done)
}

// =========================================================================
// RwLock<T> (Rust `std::sync::RwLock<T>` / Go `sync.RWMutex`)
// =========================================================================

pub type RwLock<T> = {
    mu: rt::Mutex,
    readers_cond: rt::Cond,
    writers_cond: rt::Cond,
    mut readers: Int,
    mut writer_active: Bool,
    mut waiting_writers: Int,
    mut value: T,
};

/// Create a new reader-writer lock protecting `initial`.
/// Allows multiple concurrent readers or one exclusive writer, with writer
/// preference to avoid starving writers under heavy read contention.
pub fn rwlock_new<T>(initial: T) -> RwLock<T> {
    {
        mu: rt::sync_mutex_new(),
        readers_cond: rt::sync_cond_new(),
        writers_cond: rt::sync_cond_new(),
        readers: 0,
        writer_active: false,
        waiting_writers: 0,
        value: initial,
    }
}

/// Acquire shared read access to `rw`, run `f(value)` concurrently with
/// other readers, and release the read lock before returning `f`'s result.
pub fn rwlock_read<T, R>(rw: RwLock<T>, f: fn(T) -> R) -> R {
    let val = rt::sync_mutex_protect(rw.mu, () => {
        while rw.writer_active || rw.waiting_writers > 0 {
            rt::sync_cond_wait(rw.readers_cond, rw.mu);
        }
        rw.readers = rw.readers + 1;
        rw.value
    });
    let result = f(val);
    rt::sync_mutex_protect(rw.mu, () => {
        rw.readers = rw.readers - 1;
        if rw.readers == 0 {
            rt::sync_cond_signal(rw.writers_cond);
        }
    });
    result
}

/// Acquire exclusive write access to `rw`, run `f(current)` returning
/// `(next_value, result)`, store `next_value`, and release the write lock.
pub fn rwlock_write<T, R>(rw: RwLock<T>, f: fn(T) -> (T, R)) -> R {
    let cur = rt::sync_mutex_protect(rw.mu, () => {
        rw.waiting_writers = rw.waiting_writers + 1;
        while rw.writer_active || rw.readers > 0 {
            rt::sync_cond_wait(rw.writers_cond, rw.mu);
        }
        rw.waiting_writers = rw.waiting_writers - 1;
        rw.writer_active = true;
        rw.value
    });
    let (next_val, result) = f(cur);
    rt::sync_mutex_protect(rw.mu, () => {
        rw.value = next_val;
        rw.writer_active = false;
        if rw.waiting_writers > 0 {
            rt::sync_cond_signal(rw.writers_cond);
        } else {
            rt::sync_cond_broadcast(rw.readers_cond);
        }
    });
    result
}
