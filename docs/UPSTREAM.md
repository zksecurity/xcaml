# Upstream OCaml Fork & Sync Strategy

## Fork Origin

- **Upstream repository:** `https://github.com/ocaml/ocaml.git` (configured as Git remote `upstream`)
- **Base release tag:** `5.5.2` (also tagged locally as `ocaml-5.5.2`, commit `c7b6787eb`)
- **History:** Full upstream Git commit history is preserved intact in this repository.

## Licensing & Attribution

OCaml is licensed under the **GNU Lesser General Public License (LGPL) version 2.1 with the special linking exception**, as documented in [LICENSE](../LICENSE).

All XCaml changes:
- Preserve original INRIA copyright headers and [LICENSE](../LICENSE) unmodified.
- Use LGPL-2.1-with-linking-exception for new files in `xcaml/` so linking XCaml programs against the OCaml runtime and compiler-libs remains clean and unambiguous.

## Isolation Strategy for Low-Friction Upstream Merges

To make tracking future OCaml 5.x releases straightforward:

1. **Keep XCaml code in `xcaml/`:**
   - The XCaml lexer, parser, surface AST, lowering pass, provenance tracker, diagnostic engine, module resolver, formatter, and unified CLI live in `xcaml/`.
   - They link directly against OCaml's `compilerlibs/ocamlcommon.cmxa` and `compilerlibs/ocamloptcomp.cmxa`.
2. **Minimize intrusive patches to upstream files:**
   - Do not delete upstream language features (such as objects/classes) from the backend during bootstrap; simply omit them from XCaml's frontend.
   - When an upstream file *must* be modified (for example, adding a constraint-provenance hook in `typing/`), keep the diff small, well-commented with `(* XCAML: ... *)`, and guarded so upstream OCaml `.ml` compilation and `testsuite/` remain 100% unaffected.
3. **Upstream sync workflow:**
   ```bash
   git fetch upstream --tags
   git checkout -b sync/ocaml-5.x.y main
   git merge --no-ff 5.x.y
   # Resolve any Parsetree / Typedtree / Errortrace API changes in xcaml/src/
   ./configure --prefix="$(pwd)/_install"
   make -j"$(nproc)" && make install
   make -C xcaml && make -C xcaml test
   make -C testsuite one DIR=tests/basic
   ```
4. **Track modifications to upstream files:**
   All upstream modifications are strictly opt-in (gated by `xc_*` runtime flags defaulting to `false` or `[@xcaml.*]` attributes) so upstream OCaml `.ml`/`.mli` compilation and `ocaml/testsuite/` remain 100% unaffected (see [RFC 0006](rfcs/0006-ocaml-compiler-fork-extensions.md)):
   - `ocaml/typing/types.mli`, `ocaml/typing/types.ml`: Opt-in unifier constraint provenance table recorded in `link_type` (`xc_provenance_enabled`, `xc_current_loc`, `xc_reset_provenance`, `xc_lookup_provenance`).
   - `ocaml/typing/typemod.mli`, `ocaml/typing/typemod.ml`: Opt-in multi-error typecheck recovery in `type_structure` (`xc_recover_errors`, `xc_reset_errors`, `xc_get_errors`, `xc_poison_env_for_item`).
   - `ocaml/typing/typecore.mli`, `ocaml/typing/typecore.ml`: `Xcaml_error of string * string` plus attribute-gated `[@xcaml.binop]`, `[@xcaml.unop]`, `[@xcaml.eq]`/`[@xcaml.neq]` (`E0025`), `[@xcaml.method]` (`E0026`), `[@xcaml.show]`/`[@xcaml.println]`/`[@xcaml.dbg]`, `Types.xc_current_loc` tracking, and `type_approx` guard.
   - `ocaml/lambda/simplif.ml`: `xc_eliminate_packs` pass eliminating `Xc_pack2..12` minor-heap allocations via beta-elimination and worker/wrapper uncurrying.
