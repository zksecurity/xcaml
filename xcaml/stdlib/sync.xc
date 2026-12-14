/// Standard library `std::sync` — OCaml 5.5 multicore Domains, Atomics, and Mutexes.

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
