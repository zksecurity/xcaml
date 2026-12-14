# 10. Testing, Formatting, Linting, and Diagnostics

XCaml treats developer ergonomics as a core compiler responsibility, following Rust's Cargo workflow closely.

## Writing and Running Tests (`xcaml test`)

Annotate any zero-argument test function with `#[test]` inside `src/` or in standalone integration test files under `tests/*.xc`:

```rust
#[test]
fn test_math() {
    assert_eq(2 + 2, 4);
    assert_ne(2 + 2, 5);
}
```

Run `xcaml test` (or `xcaml test --json` in CI). XCaml compiles all modules and test files into a single native test runner and reports each test's outcome.

## Canonical Formatting (`xcaml fmt`)

Format an entire project (preserving comments and doc comments) with:

```bash
xcaml fmt
xcaml fmt --check   # exits non-zero in CI if any file needs formatting
```

## Clippy-Style Linting (`xcaml lint`) & Auto-Fix (`xcaml fix`)

`xcaml lint` combines compiler warnings (`W0001` non-exhaustive match, `W0002` unreachable arm, `W0003` unused variable) with static Clippy-style lints (`L0001`–`L0008`, such as redundant boolean comparisons, needless `if-else`, unused `mut`, double negation, and naming conventions):

```bash
xcaml lint --deny-warnings
xcaml fix --dry-run
xcaml fix
```

`xcaml fix` applies every `machine_applicable` suggestion safely in place.

## Understanding Diagnostics (`xcaml explain`)

Every error, warning, and lint has a stable code and built-in explanation:

```bash
xcaml explain E0012   # incompatible type with constraint provenance
xcaml explain E0013   # wrong argument count (no accidental partial application)
xcaml explain E0020   # private item accessed across module boundary
xcaml explain L0001   # redundant boolean comparison
```
