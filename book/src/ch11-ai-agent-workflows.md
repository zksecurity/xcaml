# 11. First-Class AI Coding Agent Workflows

XCaml is explicitly designed so AI coding agents can read, generate, verify, and repair code with minimal tokens and zero brittle terminal-scraping.

## Deterministic JSON Everywhere (`--json`)

Every diagnostic-producing command supports `--json` with a versioned schema (`"schema_version": 1`):

```bash
xcaml check --json
xcaml build --json
xcaml test --json
xcaml lint --json
xcaml fix --json
```

Diagnostics include exact 1-based line/column spans, `primary` vs secondary provenance spans, human-readable `helps`, and typed `suggestions` with `applicability` (`"machine_applicable"`, `"maybe_incorrect"`, etc.).

## Semantic Queries Directly Over the Typedtree

Agents can inspect inferred types and exported APIs without launching an LSP server:

```bash
# Inferred XCaml type at file:line:col
xcaml type-of src/main.xc:6:9 --json

# All top-level symbols, visibility, spans, and inferred signatures
xcaml symbols src/account.xc --json
```

## Recommended Agent Repair Loop

1. Edit `.xc` files.
2. Run `xcaml check --json` — inspect `code`, multi-span provenance, and `suggestions`.
3. Run `xcaml fix --json` to auto-apply safe lint/warning fixes and `xcaml fmt` to canonicalize formatting.
4. Run `xcaml test --json` to verify functional correctness natively.
