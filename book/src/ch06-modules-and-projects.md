# 6. Modules, Visibility, and Cargo-Style Projects

XCaml follows Rust's Cargo conventions so any project has a predictable layout without maintaining source lists or `.mli` interface files.

## Standard Project Layout

```text
my-project/
├── xcaml.toml              # Crate manifest
├── xcaml-toolchain.toml    # Optional pinned toolchain for xcamlup
├── src/
│   ├── lib.xc              # Crate library root (`use crate::Item;`)
│   ├── main.xc             # Default binary (`xcaml run`)
│   ├── account.xc          # Module `crate::account`
│   ├── crypto/
│   │   ├── mod.xc          # Optional module `crate::crypto`
│   │   └── hash.xc         # Module `crate::crypto::hash`
│   └── bin/
│       └── worker.xc       # Extra binary (`xcaml run --bin worker`)
├── examples/
│   └── demo.xc             # Runnable example (`xcaml run --example demo`)
└── tests/
    └── integration.xc      # Integration tests (`xcaml test`)
```

Create a binary crate with `xcaml new my-app` or a library crate with `xcaml new --lib my-lib`.

## Explicit Imports (`use`)

Every dependency on another module is explicit:

```rust
use crate::account;                 // qualifies as account::withdraw(...)
use crate::account::Account;        // brings Account into scope
use crate::account::{Account, withdraw};
use crate::crypto::hash as h;       // aliased module import
use crate::add;                     // imports `pub fn add` from src/lib.xc
use std::json;                      // standard library module
```

## Private by Default & `pub`

All top-level `fn`, `type`, `effect`, and `let` declarations are **private** to their file unless marked `pub`. XCaml enforces visibility statically across modules and reports violations with `E0020`.

## Automatic Build Order & Cycle Detection

You never list compilation order manually. `xcaml` inspects all `use crate::...` imports, computes a topological build order automatically, and reports circular module dependencies with `E0030` showing the full cycle trace.
