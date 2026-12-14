/// Standard library `std::time` — wall clock, elapsed timing, and sleep.

pub fn now_unix_secs() -> Int { rt::time_unix_secs() }
pub fn now_unix_millis() -> Int { rt::time_unix_millis() }
pub fn monotonic_ms() -> Int { rt::time_monotonic_ms() }
pub fn sleep_ms(ms: Int) -> Unit { rt::time_sleep_ms(ms) }

pub fn elapsed_ms(start_ms: Int) -> Int {
    monotonic_ms() - start_ms
}
