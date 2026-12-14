/// Standard library `std::testing` — assertion helpers for `#[test]` functions.

pub fn assert(cond: Bool) -> Unit { rt::test_assert(cond) }
pub fn assert_eq<T>(a: T, b: T) -> Unit { rt::test_assert_eq(a, b) }
pub fn assert_ne<T>(a: T, b: T) -> Unit { rt::test_assert_ne(a, b) }
pub fn fail<T>(msg: String) -> T { panic(msg) }
