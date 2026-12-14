# 9. Multicore Concurrency

XCaml inherits OCaml 5.5's true parallel multicore runtime with a parallel minor/major garbage collector. You can run CPU-bound code across all hardware cores via `std::sync` without fighting lifetimes or borrow-checker annotations.

## Spawning Domains and Joining Results

A `Domain<T>` is an OS thread running a parallel OCaml 5 domain:

```rust
use std::sync;

fn fib(n: Int) -> Int {
    if n <= 1 { n } else { fib(n - 1) + fib(n - 2) }
}

fn main() {
    let d1 = sync::spawn(() => fib(32));
    let d2 = sync::spawn(() => fib(32));
    let r1 = sync::join(d1);
    let r2 = sync::join(d2);
    println_int(r1 + r2);
}
```

## Lock-Free Atomics and Scoped Mutexes

Use `Atomic<T>` for lock-free shared counters and `mutex_protect` for RAII-style critical sections (automatically unlocking even if an error or panic occurs):

```rust
use std::sync;

fn main() {
    let hits = sync::atomic_new(0);
    let lock = sync::mutex_new();

    let worker = sync::spawn(() => {
        let _ = sync::atomic_fetch_add(hits, 10);
        sync::mutex_protect(lock, () => 42)
    });

    let res = sync::join(worker);
    println_int(res + sync::atomic_get(hits)); // 52
}
```
