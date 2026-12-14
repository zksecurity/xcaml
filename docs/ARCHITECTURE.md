# XCaml Compiler Architecture

This document maps the OCaml 5.5.2 compiler architecture and documents how XCaml plugs into it without duplicating battle-tested compiler infrastructure.

## 1. OCaml 5.5.2 Compiler Subsystems

OCaml's compiler pipeline flows through well-separated directories (compiled into `compilerlibs/ocamlcommon.cmxa`, `ocamlbytecomp.cmxa`, and `ocamloptcomp.cmxa`):

| Subsystem | Directory | Responsibilities | Reused by XCaml? |
|---|---|---|---|
| **Utilities** | `utils/` | `Clflags`, `Config`, `Load_path`, `Warnings`, `Misc`, `Strongly_connected_components`, `Diffing` | Reused directly |
| **Parsing** | `parsing/` | `Location`, `Longident`, `Asttypes`, `Parsetree`, `Ast_helper`, `Ast_invariants`, `Unit_info` | `Parsetree`, `Location`, `Ast_helper`, `Unit_info` reused; XCaml replaces `Lexer`/`Parser` for `.xc` |
| **Typing** | `typing/` | `Env`, `Types`, `Ctype` (unification), `Typecore`, `Typemod`, `Typedecl`, `Typetexp`, `Parmatch` (exhaustiveness), `Errortrace`, `Typedtree`, `Includemod` | Reused directly in-process; XCaml intercepts structured `Typecore`/`Env`/`Typetexp` errors and `Warnings` |
| **Lambda IR** | `lambda/` | `Lambda`, `Translcore`, `Translmod`, `Matching` (decision trees), `Simplif` | Reused 100% |
| **Middle End** | `middle_end/` | Closure conversion (`closure/`) and Flambda optimizer (`flambda/`) | Reused 100% |
| **Native Backend** | `asmcomp/` | `Cmmgen`, instruction selection (`Selection`), register allocation (`Coloring`/`Linscan`), scheduling, assembly emission (`Emit`), native linking (`Asmlink`) | Reused 100% |
| **Runtime & GC** | `runtime/` | OCaml 5 multicore runtime, generational minor/major GC, domains, effect handler fiber stacks | Reused 100% |
| **Driver** | `driver/` | `Compmisc`, `Compenv`, `Compile_common`, `Optcompile`, `Compile` | Reused via `compilerlibs` |

## 2. XCaml Compilation Pipeline

```text
  .xc source files + xcaml.toml
               │
               ▼
  [ Xcaml_module ]  Directory discovery, import graph, topological sort, cycle check (E0030)
               │
               ▼
  [ Xcaml_lexer ]   Hand-written lexer with exact Location.t spans & lex error recovery
               │
               ▼
  [ Xcaml_parser ]  Recursive-descent + Pratt parser -> Xcaml_ast.program (+ syntax recovery)
               │
               ├──► [ Xcaml_provenance ]  Indexes fn defs, param spans, constraint origins, call sites
               │
               ▼
  [ Xcaml_lower ]   Lowers Xcaml_ast -> OCaml 5.5.2 Parsetree.structure
                    - Automatic SCC recursion detection
                    - Nominal uncurried arity packs (__xc_0, __xc_1, __xc_2, ...)
                    - PascalCase type mangling (Account -> xc_t_Account)
                    - Explicit pub visibility interface generation
               │
               ▼
  [ OCaml Typemod.type_implementation ]  Full Hindley-Milner inference, unification, exhaustiveness
               │
               ├──(on error/warning)──► [ Xcaml_diag + Xcaml_type_print + Xcaml_provenance ]
               │                        Structured Diagnostic -> Multi-span TTY or JSON
               │
               ├──(on query)──────────► [ Xcaml_query ]  Typedtree lookup (type-of, symbols)
               │
               ▼
  [ OCaml Optcompile / Asmgen / Asmlink ]  Lambda -> Clambda/Flambda -> Cmm -> x86_64/ARM64 Native Binary
```

## 3. Why In-Process `compiler-libs` Instead of External Transpilation

An external transpiler that emits `.ml` text and parses OCaml's stderr strings cannot deliver Rust/Elm-quality diagnostics or fast semantic queries. Linking `xcaml` directly against `compilerlibs/ocamlcommon.cmxa` and `compilerlibs/ocamloptcomp.cmxa` gives XCaml:

1. **Exact `.xc` source locations** directly in `Parsetree` and `Typedtree` nodes without line-directive drift.
2. **Typed compiler errors** — `Xcaml_diag` pattern-matches directly on `Typecore.Error`, `Env.Error`, `Typetexp.Error`, `Typedecl.Error`, `Typemod.Error`, `Errortrace.unification_error`, and `Warnings.t`.
3. **XCaml-native type printing** — `Xcaml_type_print` walks `Types.type_expr` directly to render `fn(Int, Int) -> Int` and `Result<Account, TransferError>` instead of raw OCaml internal types.
4. **Zero-copy `Typedtree` inspection** — `xcaml type-of` and `xcaml symbols` inspect the real typed AST in milliseconds.
5. **Single native binary** — `xcaml` compiles `.xc` directly to `.cmx`/`.o` and native executables using OCaml's real backend.

## 4. Key Extension Points for Future Work

- **Deep Constraint Provenance (`typing/ctype.ml`, `typing/typecore.ml`):** Currently `xcaml_provenance.ml` captures local parameter constraint sites (annotations, operators, field access, conditionals, call sites). Future work can attach provenance tags directly to `Types.type_expr` / `Ctype.unify` for multi-hop cross-function inference traces.
- **Uncurried Register Calling Convention (`lambda/translcore.ml`):** Currently multi-argument functions use nominal `__xc_k` packs (`k = 0` immediate, `k = 1` `[@@unboxed]`, `k >= 2` flat inline constructor block). Future optimization in `translcore.ml` can lower direct calls to `__xc_k` functions into multi-argument register-passed `Lapply` calls with zero allocation.
- **LSP (`xcaml lsp`):** `Xcaml_compiler.check_module` + `Xcaml_query` already produce typed trees and structured diagnostics in-process, forming the direct foundation for a Language Server Protocol frontend.
