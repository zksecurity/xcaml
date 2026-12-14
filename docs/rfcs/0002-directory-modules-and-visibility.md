# RFC 0002: Directory-Based Modules, Explicit Imports, and `pub` Visibility

- **Status:** Accepted (Implemented in v0.1)
- **Area:** Module System / Build System

## Problem

OCaml's traditional compilation-unit model requires:
- Flat file naming or manual module-alias boilerplate (`dune` wrapping),
- Manual dependency ordering or external build systems (`dune`),
- Everything public by default unless a separate `.mli` file is maintained for every `.ml` file.

## Proposed Solution

Adopt a Rust-inspired, convention-over-configuration module system:

1. **Project layout:**
   ```text
   my-project/
   ├── xcaml.toml
   ├── src/
   │   ├── main.xc           # Binary entry point (crate root for bin)
   │   ├── lib.xc            # Optional library root
   │   ├── account.xc        # Module `crate::account`
   │   └── crypto/
   │       └── hash.xc       # Module `crate::crypto::hash`
   └── tests/                # Optional integration tests
   ```
2. **Explicit imports:**
   - `use crate::crypto::hash;` — brings module `hash` into scope (`hash::digest(...)`)
   - `use crate::account::Account;` — brings type `Account` (and its constructors/record fields via module qualification) into scope
   - `use crate::account::{Account, withdraw};` — imports multiple items
   - `use crate::crypto::hash as h;` — aliased module import
   - `use std::list;` — standard library namespace import
3. **Private by default, `pub` to export:**
   - Top-level `fn`, `type`, and `let` items are private unless marked `pub`.
   - No `.mli` files are required. During compilation of a module `M`, XCaml computes its exported public interface directly from `pub` annotations and enforces visibility statically, emitting `E0020` when another module references a private item.
4. **Automatic compilation order & cycle detection:**
   - `Xcaml_module` parses `use crate::...` declarations from all discovered `.xc` files under `src/`, builds the dependency DAG, topologically sorts modules, and emits a structured cycle diagnostic (`E0030`) with the full import chain if a cycle exists.
5. **OCaml compilation unit mapping:**
   - Module `crate::crypto::hash` compiles to OCaml unit `Xc_crate__crypto__hash` (`.cmi`, `.cmx`, `.o`) inside `target/<profile>/`, preventing flat-filename collisions (`src/a/util.xc` and `src/b/util.xc` coexist cleanly!).

## Alternative Designs

- **Flat OCaml module names:** Breaks when two subdirectories contain files with the same basename (e.g. `foo/mod.xc` and `bar/mod.xc`).
- **Auto-generated `.mli` text files:** Slower and fragile; checking visibility directly in `Xcaml_module` + OCaml's module signatures avoids extra files while delivering better `E0020` diagnostics.

## Open Questions

- Supporting mutually recursive `.xc` files via OCaml's `module rec` on strongly connected components is deferred to a future RFC.
