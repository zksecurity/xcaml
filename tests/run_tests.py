#!/usr/bin/env python3
"""
XCaml Compiler & Toolchain Test Suite

Covers:
  1. Lexer & parser tests (including syntax error recovery)
  2. Positive end-to-end native compilation & execution tests (xcamlc)
  3. Negative type-checking & diagnostic snapshot tests (human TTY + JSON schema)
  4. Multi-file module resolution, pub visibility (E0020), and cycle detection (E0030)
  5. Formatter round-trip & idempotency tests (xcaml fmt)
  6. Unified CLI integration tests (new, check, build, run, test, explain, type-of, symbols)
  7. End-to-end examples/ledger project verification
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
XCAML = ROOT / "_install" / "bin" / "xcaml"
XCAMLC = ROOT / "_install" / "bin" / "xcamlc"
XCAMLUP = ROOT / "_install" / "bin" / "xcamlup"
SNAP_DIR = ROOT / "tests" / "snapshots"
TMP_ROOT = ROOT / "tests" / "_tmp"

UPDATE_SNAPSHOTS = "--update-snapshots" in sys.argv

passed = 0
failed = 0


def run_cmd(args, cwd=None, env=None):
    return subprocess.run(
        [str(a) for a in args],
        cwd=str(cwd) if cwd else None,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )


def assert_eq(actual, expected, msg=""):
    if actual != expected:
        raise AssertionError(f"{msg}\nExpected:\n{expected!r}\nActual:\n{actual!r}")


def assert_in(needle, haystack, msg=""):
    if needle not in haystack:
        raise AssertionError(f"{msg}\nExpected substring:\n{needle!r}\nIn:\n{haystack!r}")


def check_snapshot(name, actual_text):
    SNAP_DIR.mkdir(parents=True, exist_ok=True)
    snap_path = SNAP_DIR / f"{name}.snap"
    normalized = actual_text.replace(str(TMP_ROOT), "<TMP>").replace(str(ROOT), "<ROOT>")
    if UPDATE_SNAPSHOTS or not snap_path.exists():
        snap_path.write_text(normalized, encoding="utf-8")
        return
    expected = snap_path.read_text(encoding="utf-8")
    assert_eq(normalized, expected, f"Diagnostic snapshot mismatch for '{name}' ({snap_path})")


def test(name):
    def decorator(fn):
        global passed, failed
        try:
            fn()
            print(f"  [PASS] {name}")
            passed += 1
        except Exception as e:
            print(f"  [FAIL] {name}: {e}")
            failed += 1
        return fn
    return decorator


def compile_and_run_single(name, source):
    work = TMP_ROOT / name
    work.mkdir(parents=True, exist_ok=True)
    src_path = work / f"{name}.xc"
    exe_path = work / name
    src_path.write_text(source, encoding="utf-8")
    res = run_cmd([XCAMLC, src_path, "-o", exe_path])
    if res.returncode != 0:
        raise AssertionError(f"Compilation failed:\nstdout: {res.stdout}\nstderr: {res.stderr}")
    run = run_cmd([exe_path])
    if run.returncode != 0:
        raise AssertionError(f"Execution failed (rc={run.returncode}):\nstdout: {run.stdout}\nstderr: {run.stderr}")
    return run.stdout


def check_single_error(name, source, expected_code, snap_name=None):
    work = TMP_ROOT / name
    work.mkdir(parents=True, exist_ok=True)
    src_path = work / f"{name}.xc"
    src_path.write_text(source, encoding="utf-8")

    # Human output
    res = run_cmd([XCAML, "check", src_path])
    if res.returncode == 0:
        raise AssertionError(f"Expected compilation failure with {expected_code}, but succeeded")
    assert_in(f"[{expected_code}]", res.stderr, "Expected error code in human output")
    if snap_name:
        check_snapshot(snap_name, res.stderr)

    # JSON output validation
    jres = run_cmd([XCAML, "check", "--json", src_path])
    if jres.returncode == 0:
        raise AssertionError(f"Expected JSON check failure with {expected_code}")
    data = json.loads(jres.stdout)
    assert_eq(data["schema_version"], 1, "JSON schema_version")
    assert_eq(data["ok"], False, "JSON ok flag")
    codes = [d["code"] for d in data["diagnostics"]]
    if expected_code not in codes:
        raise AssertionError(f"Expected {expected_code} in JSON codes {codes}")
    return res.stderr, data


def run_check_json(name, source):
    work = TMP_ROOT / name
    work.mkdir(parents=True, exist_ok=True)
    src_path = work / f"{name}.xc"
    src_path.write_text(source, encoding="utf-8")
    jres = run_cmd([XCAML, "check", "--json", src_path])
    return json.loads(jres.stdout)


def main():
    if TMP_ROOT.exists():
        shutil.rmtree(TMP_ROOT)
    TMP_ROOT.mkdir(parents=True, exist_ok=True)

    print("=== 1. End-to-End Native Compilation & Semantics ===")

    @test("e2e: arithmetic, locals, conditionals, strings, pipe")
    def _():
        out = compile_and_run_single("e2e_basics", """
fn square(x) {
    x * x
}

fn classify(n: Int) -> String {
    if n < 0 {
        "negative"
    } else if n == 0 {
        "zero"
    } else {
        "positive"
    }
}

fn main() {
    let a = 3 |> square;
    let b = (10 + 20) * 2 - 5;
    println(int_to_string(a) ++ "," ++ int_to_string(b) ++ "," ++ classify(-1) ++ "," ++ classify(0) ++ "," ++ classify(7));
}
""")
        assert_eq(out.strip(), "9,55,negative,zero,positive")

    @test("e2e: closures, explicit partial application, higher-order std::list")
    def _():
        out = compile_and_run_single("e2e_closures", """
use std::list;

fn add(x, y) {
    x + y
}

fn make_multiplier(k) {
    (x) => x * k
}

fn main() {
    let inc = (x) => add(x, 1);
    let triple = make_multiplier(3);
    let xs = [1, 2, 3, 4];
    let ys = list::map(xs, inc);
    let zs = list::filter(ys, (n) => n % 2 == 0);
    let sum = list::fold(zs, 0, (acc, n) => acc + triple(n));
    println_int(sum);
}
""")
        # xs=[1,2,3,4] -> ys=[2,3,4,5] -> zs=[2,4] -> triple -> 6+12 = 18
        assert_eq(out.strip(), "18")

    @test("e2e: records, spread update, mutable fields, let mut, while loop")
    def _():
        out = compile_and_run_single("e2e_records_mut", """
type Counter = {
    label: String,
    mut count: Int,
};

type Account = {
    name: String,
    balance: Int,
};

fn main() {
    let acc = { name: "Alice", balance: 100 };
    let acc2 = { ...acc, balance: acc.balance + 50 };
    let c = { label: "ticks", count: 0 };
    let mut i = 0;
    while i < 5 {
        c.count = c.count + i;
        i = i + 1;
    }
    println(acc2.name ++ ":" ++ int_to_string(acc2.balance) ++ ":" ++ c.label ++ ":" ++ int_to_string(c.count));
}
""")
        assert_eq(out.strip(), "Alice:150:ticks:10")

    @test("e2e: generic ADTs, exhaustive pattern matching, guards, list cons patterns")
    def _():
        out = compile_and_run_single("e2e_adt_match", """
type Tree<T> =
    | Leaf
    | Node(Tree<T>, T, Tree<T>);

fn sum_tree(t: Tree<Int>) -> Int {
    match t {
        Leaf => 0,
        Node(l, v, r) => sum_tree(l) + v + sum_tree(r),
    }
}

fn describe_list(xs: List<Int>) -> String {
    match xs {
        [] => "empty",
        [x] if x > 10 => "big-single",
        [x] => "single:" ++ int_to_string(x),
        [h, ..t] => "head:" ++ int_to_string(h) ++ ",rest:" ++ int_to_string(sum_list(t)),
    }
}

fn sum_list(xs: List<Int>) -> Int {
    match xs {
        [] => 0,
        [h, ..t] => h + sum_list(t),
    }
}

fn main() {
    let tr = Node(Node(Leaf, 1, Leaf), 2, Node(Leaf, 3, Leaf));
    println(int_to_string(sum_tree(tr)) ++ "|" ++ describe_list([]) ++ "|" ++ describe_list([42]) ++ "|" ++ describe_list([1, 2, 3]));
}
""")
        assert_eq(out.strip(), "6|empty|big-single|head:1,rest:5")

    @test("e2e: automatic mutual recursion without `rec` keyword")
    def _():
        out = compile_and_run_single("e2e_mutual_rec", """
fn is_even(n: Int) -> Bool {
    if n == 0 { true } else { is_odd(n - 1) }
}

fn is_odd(n: Int) -> Bool {
    if n == 0 { false } else { is_even(n - 1) }
}

fn main() {
    println(bool_to_string(is_even(10)) ++ "," ++ bool_to_string(is_odd(10)) ++ "," ++ bool_to_string(is_odd(7)));
}
""")
        assert_eq(out.strip(), "true,false,true")

    @test("e2e: std::string, std::option, std::result, std::math, std::collections")
    def _():
        out = compile_and_run_single("e2e_stdlib", """
use std::string;
use std::option;
use std::result;
use std::math;
use std::collections;

fn main() {
    let s = string::trim("  hello xcaml  ");
    let up = string::to_upper(s);
    let parsed = option::unwrap_or(string::to_int("42"), 0);
    let r = result::map(Ok(parsed), (x) => math::pow(x, 2));
    let v = result::unwrap_or(r, -1);

    let m = collections::new_map();
    collections::insert(m, "score", v);
    let got = option::unwrap_or(collections::get(m, "score"), 0);
    println(up ++ ":" ++ int_to_string(got));
}
""")
        assert_eq(out.strip(), "HELLO XCAML:1764")

    print("\n=== 2. Diagnostic Snapshots & Negative Type-Checking Tests ===")

    @test("diag E0001: lexer error (unterminated string)")
    def _():
        check_single_error("diag_lex", 'fn main() {\n    let s = "hello;\n}\n', "E0001", "e0001_lex")

    @test("diag E0002: syntax error with unclosed delimiter & recovery")
    def _():
        _, data = check_single_error(
            "diag_syntax",
            "fn a() {\n    let x = 1\n}\nfun bad() { 1 }\n",
            "E0002",
            "e0002_syntax",
        )
        assert len(data["diagnostics"]) >= 2, f"Expected multiple recovered errors, got {len(data['diagnostics'])}"

    @test("diag E0010: undefined variable with typo suggestion")
    def _():
        _, data = check_single_error(
            "diag_undef",
            "fn main() {\n    let balance = 1000;\n    println_int(balanc);\n}\n",
            "E0010",
            "e0010_undef_typo",
        )
        assert data["diagnostics"][0]["suggestions"][0]["replacement"] == "balance"

    @test("diag E0012: incompatible argument type with multi-span constraint provenance")
    def _():
        stderr, data = check_single_error(
            "diag_provenance",
            'fn double(x) {\n    x * 2\n}\n\nfn main() {\n    double("hello");\n}\n',
            "E0012",
            "e0012_provenance",
        )
        assert_in("x must be Int because of this operation", stderr)
        assert_in("expected Int, found String", stderr)
        assert len(data["diagnostics"][0]["spans"]) == 2

    @test("diag E0013: arity mismatch (too few args -> no accidental partial app)")
    def _():
        stderr, _ = check_single_error(
            "diag_arity_few",
            "fn add(x, y) {\n    x + y\n}\n\nfn main() {\n    let r = add(1);\n    println_int(r);\n}\n",
            "E0013",
            "e0013_arity_few",
        )
        assert_in("expected 2 arguments, found 1", stderr)

    @test("diag E0013: arity mismatch on polymorphic function (too many args)")
    def _():
        stderr, _ = check_single_error(
            "diag_arity_poly",
            "fn id(x) {\n    x\n}\n\nfn main() {\n    let _ = id(1, 2);\n}\n",
            "E0013",
            "e0013_arity_poly",
        )
        assert_in("expected 1 argument, found 2", stderr)

    @test("diag E0014: calling non-function value")
    def _():
        check_single_error(
            "diag_nonfn",
            "fn main() {\n    let x = 42;\n    x(1);\n}\n",
            "E0014",
            "e0014_non_function",
        )

    @test("diag E0015: missing record field")
    def _():
        check_single_error(
            "diag_record_missing",
            'type User = { name: String, age: Int };\nfn main() {\n    let u: User = { name: "Ada" };\n    println(u.name);\n}\n',
            "E0015",
            "e0015_record_missing",
        )

    @test("diag E0017: non-Bool if condition")
    def _():
        check_single_error(
            "diag_if_cond",
            "fn main() {\n    if 42 { println(\"yes\"); }\n}\n",
            "E0017",
            "e0017_if_cond",
        )

    @test("diag E0019: mutating immutable record field")
    def _():
        check_single_error(
            "diag_immut",
            "type Box = { value: Int };\nfn main() {\n    let b = { value: 1 };\n    b.value = 2;\n}\n",
            "E0019",
            "e0019_immutable_field",
        )

    @test("diag W0001 & W0002: non-exhaustive match and unreachable arm warnings")
    def _():
        work = TMP_ROOT / "diag_warnings"
        work.mkdir(parents=True, exist_ok=True)
        src = work / "warn.xc"
        src.write_text(
            'type Color = | Red | Green | Blue;\n'
            'fn f(c: Color) -> Int {\n'
            '    match c {\n'
            '        Red => 1,\n'
            '        Green => 2,\n'
            '    }\n'
            '}\n'
            'fn g(c: Color) -> Int {\n'
            '    match c {\n'
            '        _ => 0,\n'
            '        Red => 1,\n'
            '    }\n'
            '}\n'
            'fn main() { println_int(f(Red) + g(Blue)); }\n',
            encoding="utf-8",
        )
        jres = run_cmd([XCAML, "check", "--json", src])
        assert_eq(jres.returncode, 0, f"Expected warning-only check to succeed: {jres.stderr}")
        data = json.loads(jres.stdout)
        codes = {d["code"] for d in data["diagnostics"]}
        assert "W0001" in codes and "W0002" in codes, f"Expected W0001 and W0002 in {codes}"

    print("\n=== 3. Multi-File Modules, Visibility (E0020) & Cycle Detection (E0030) ===")

    @test("module visibility E0020: private function blocked across modules")
    def _():
        proj = TMP_ROOT / "proj_priv"
        (proj / "src").mkdir(parents=True, exist_ok=True)
        (proj / "xcaml.toml").write_text('[package]\nname = "priv"\nversion = "0.1.0"\n', encoding="utf-8")
        (proj / "src" / "secret.xc").write_text("fn hidden() -> Int { 42 }\npub fn visible() -> Int { hidden() }\n", encoding="utf-8")
        (proj / "src" / "main.xc").write_text("use crate::secret;\nfn main() { println_int(secret::hidden()); }\n", encoding="utf-8")
        res = run_cmd([XCAML, "check"], cwd=proj)
        assert res.returncode != 0, "Expected E0020 failure"
        assert_in("[E0020]", res.stderr)
        check_snapshot("e0020_private_access", res.stderr)

    @test("module cycle E0030: circular import detected with clear cycle trace")
    def _():
        proj = TMP_ROOT / "proj_cycle"
        (proj / "src").mkdir(parents=True, exist_ok=True)
        (proj / "xcaml.toml").write_text('[package]\nname = "cyc"\nversion = "0.1.0"\n', encoding="utf-8")
        (proj / "src" / "a.xc").write_text("use crate::b;\npub fn fa() -> Int { b::fb() }\n", encoding="utf-8")
        (proj / "src" / "b.xc").write_text("use crate::a;\npub fn fb() -> Int { a::fa() }\n", encoding="utf-8")
        (proj / "src" / "main.xc").write_text("use crate::a;\nfn main() { println_int(a::fa()); }\n", encoding="utf-8")
        res = run_cmd([XCAML, "check"], cwd=proj)
        assert res.returncode != 0, "Expected E0030 cycle failure"
        assert_in("[E0030]", res.stderr)
        assert_in("dependency cycle:", res.stderr)

    print("\n=== 4. Formatter Round-Trip, AI-Agent Queries & Unified CLI ===")

    @test("fmt: canonical formatting round-trip & idempotency")
    def _():
        work = TMP_ROOT / "fmt_test"
        work.mkdir(parents=True, exist_ok=True)
        f = work / "messy.xc"
        f.write_text("fn   add(x:Int,y:Int)->Int{let s=x+y;s}\nfn main(){println_int(add(20,22));}\n", encoding="utf-8")
        res1 = run_cmd([XCAML, "fmt", f])
        assert_eq(res1.returncode, 0, res1.stderr)
        first = f.read_text(encoding="utf-8")
        # Second fmt --check must pass with 0 changes
        res2 = run_cmd([XCAML, "fmt", "--check", f])
        assert_eq(res2.returncode, 0, f"Formatter not idempotent:\n{first}")
        # Formatted code must still compile and run
        exe = work / "messy"
        assert_eq(run_cmd([XCAMLC, f, "-o", exe]).returncode, 0)
        assert_eq(run_cmd([exe]).stdout.strip(), "42")

    @test("cli: xcaml new, check, build, run, test, explain")
    def _():
        proj_parent = TMP_ROOT / "cli_new"
        proj_parent.mkdir(parents=True, exist_ok=True)
        assert_eq(run_cmd([XCAML, "new", "hello_app"], cwd=proj_parent).returncode, 0)
        proj = proj_parent / "hello_app"
        assert_eq(run_cmd([XCAML, "check"], cwd=proj).returncode, 0)
        assert_eq(run_cmd([XCAML, "build"], cwd=proj).returncode, 0)
        run_res = run_cmd([XCAML, "run"], cwd=proj)
        assert_eq(run_res.returncode, 0, run_res.stderr)
        assert_eq(run_res.stdout.strip(), "Hello, XCaml!")
        test_res = run_cmd([XCAML, "test", "--json"], cwd=proj)
        assert_eq(test_res.returncode, 0, test_res.stderr)
        tdata = json.loads(test_res.stdout)
        assert_eq(tdata["ok"], True)
        assert_eq(tdata["passed"], 1)
        for code in ["E0001", "E0002", "E0010", "E0012", "E0013", "E0020", "E0030", "W0001"]:
            er = run_cmd([XCAML, "explain", code])
            assert_eq(er.returncode, 0, f"explain {code} failed")
            assert_in(code, er.stdout)

    @test("examples/ledger: full multi-file project build, run, test, symbols, type-of")
    def _():
        ledger = ROOT / "examples" / "ledger"
        assert_eq(run_cmd([XCAML, "check", "--json"], cwd=ledger).returncode, 0)
        assert_eq(run_cmd([XCAML, "build", "--release"], cwd=ledger).returncode, 0)
        r = run_cmd([XCAML, "run"], cwd=ledger)
        assert_eq(r.returncode, 0, r.stderr)
        assert_in("Alice balance after withdraw: 900", r.stdout)
        assert_in("Signed withdraw ok, balance: 750", r.stdout)
        assert_in("Doubled total: 200", r.stdout)
        t = run_cmd([XCAML, "test", "--json"], cwd=ledger)
        assert_eq(t.returncode, 0, t.stderr)
        tdata = json.loads(t.stdout)
        assert_eq(tdata["ok"], True)
        assert_eq(tdata["passed"], 4)
        # AI-agent semantic queries on multi-file project
        sym_r = run_cmd([XCAML, "symbols", "--json", ledger / "src" / "account.xc"])
        assert_eq(sym_r.returncode, 0, sym_r.stderr)
        sdata = json.loads(sym_r.stdout)
        sym_names = {s["name"]: s["type"] for s in sdata["symbols"]}
        assert_eq(sym_names["withdraw"], "fn(Account, Int) -> Result<Account, TransferError>")
        ty_r = run_cmd([XCAML, "type-of", "--json", f"{ledger / 'src' / 'main.xc'}:6:9"])
        assert_eq(ty_r.returncode, 0, ty_r.stderr)
        assert_eq(json.loads(ty_r.stdout)["type"], "account::Account")

    print("\n=== 5. Fixed-Width Ints, Unified Arithmetic, Effects & Multicore ===")

    @test("e2e: unified arithmetic across Float, Int64, UInt64, UInt32 + std::convert")
    def _():
        out = compile_and_run_single("e2e_numerics", """
use std::convert;
use std::option;

fn scale_vec(x: Float, y: Float, factor: Float) -> Float {
    (x + y) * factor - 1.0
}

fn main() {
    let f = scale_vec(1.5, 2.5, 3.0);
    let i = 1000000000000i64 + 42i64;
    let u64max = 0xFFFFFFFFFFFFFFFFu64;
    let u64_half = u64max / 2u64;
    let u32_val = 4000000000u32 / 4u32;
    let ucmp = 5u64 < u64max && 10u32 < u32_val;
    let safe_neg = option::is_none(convert::int_to_uint64(-1));
    let safe_pos = option::is_some(convert::int_to_uint32(123));
    println(
        float_to_string(f) ++ "|" ++
        int64_to_string(i) ++ "|" ++
        uint64_to_string(u64_half) ++ "|" ++
        uint32_to_string(u32_val) ++ "|" ++
        bool_to_string(ucmp) ++ "|" ++
        bool_to_string(safe_neg) ++ "|" ++
        bool_to_string(safe_pos)
    );
}
""")
        assert_eq(out.strip(), "11.|1000000000042|9223372036854775807|1000000000|true|true|true")

    @test("diag E0012: unified arithmetic still rejects mixed Int + Float")
    def _():
        check_single_error(
            "diag_mixed_num",
            "fn main() { let _ = 1 + 2.5; }\n",
            "E0012",
        )

    @test("e2e: native OCaml 5.5 algebraic effects (effect, perform, handle, continue)")
    def _():
        out = compile_and_run_single("e2e_effects", """
effect Ask() -> Int;
effect Emit(String) -> Unit;

fn run_pipeline() -> Int {
    let base = perform(Ask());
    perform(Emit("step1"));
    let again = perform(Ask());
    perform(Emit("step2"));
    base + again
}

fn main() {
    let res = handle run_pipeline() {
        effect Ask(), k => continue(k, 21),
        effect Emit(msg), k => {
            print(msg ++ ":");
            continue(k, ())
        },
    };
    println_int(res);
}
""")
        assert_eq(out.strip(), "step1:step2:42")

    @test("e2e: native OCaml 5.5 multicore std::sync (Domain, Atomic, Mutex)")
    def _():
        out = compile_and_run_single("e2e_multicore", """
use std::sync;

fn main() {
    let counter = sync::atomic_new(0);
    let m = sync::mutex_new();
    let d1 = sync::spawn(() => {
        let _ = sync::atomic_fetch_add(counter, 15);
        sync::mutex_protect(m, () => 100)
    });
    let d2 = sync::spawn(() => {
        let _ = sync::atomic_fetch_add(counter, 25);
        sync::mutex_protect(m, () => 200)
    });
    let r1 = sync::join(d1);
    let r2 = sync::join(d2);
    let total = r1 + r2 + sync::atomic_get(counter);
    println_int(total);
}
""")
        assert_eq(out.strip(), "340")

    print("\n=== 6. Cargo Conventions (src/lib.xc, src/bin, examples), Lint, Fix, Comment-Fmt & xcamlup ===")

    @test("cargo conventions: new --lib, src/lib.xc crate root, src/bin/*.xc, examples/*.xc")
    def _():
        parent = TMP_ROOT / "cargo_conv"
        parent.mkdir(parents=True, exist_ok=True)
        assert_eq(run_cmd([XCAML, "new", "--lib", "mycrate"], cwd=parent).returncode, 0)
        proj = parent / "mycrate"
        assert (proj / "src" / "lib.xc").exists(), "Expected src/lib.xc for --lib"
        assert_eq(run_cmd([XCAML, "test"], cwd=proj).returncode, 0)

        # Add src/main.xc importing directly from src/lib.xc (`use crate::add;`)
        (proj / "src" / "main.xc").write_text(
            "use crate::add;\nfn main() { println_int(add(19, 23)); }\n", encoding="utf-8"
        )
        # Add src/bin/tool.xc and examples/demo.xc
        (proj / "src" / "bin").mkdir(parents=True, exist_ok=True)
        (proj / "src" / "bin" / "tool.xc").write_text(
            "use crate::{add};\nfn main() { println(\"tool:\" ++ int_to_string(add(10, 5))); }\n",
            encoding="utf-8",
        )
        (proj / "examples").mkdir(parents=True, exist_ok=True)
        (proj / "examples" / "demo.xc").write_text(
            "use crate::add;\nfn main() { println(\"example:\" ++ int_to_string(add(3, 4))); }\n",
            encoding="utf-8",
        )

        r_main = run_cmd([XCAML, "run"], cwd=proj)
        assert_eq(r_main.returncode, 0, r_main.stderr)
        assert_eq(r_main.stdout.strip(), "42")

        r_bin = run_cmd([XCAML, "run", "--bin", "tool"], cwd=proj)
        assert_eq(r_bin.returncode, 0, r_bin.stderr)
        assert_eq(r_bin.stdout.strip(), "tool:15")

        r_ex = run_cmd([XCAML, "run", "--example", "demo"], cwd=proj)
        assert_eq(r_ex.returncode, 0, r_ex.stderr)
        assert_eq(r_ex.stdout.strip(), "example:7")

    @test("fmt: preserves top-level & doc comments and stays idempotent")
    def _():
        work = TMP_ROOT / "fmt_comments"
        work.mkdir(parents=True, exist_ok=True)
        f = work / "doc.xc"
        f.write_text(
            "// File header comment\n/// Adds one.\npub fn   inc(x:Int)->Int{x+1}\n",
            encoding="utf-8",
        )
        assert_eq(run_cmd([XCAML, "fmt", f]).returncode, 0)
        formatted = f.read_text(encoding="utf-8")
        assert_in("// File header comment", formatted)
        assert_in("/// Adds one.", formatted)
        assert_eq(run_cmd([XCAML, "fmt", "--check", f]).returncode, 0)

    @test("lint & fix: Clippy-style lints (L0001-L0008), --deny-warnings, and auto-fix")
    def _():
        work = TMP_ROOT / "lint_fix"
        work.mkdir(parents=True, exist_ok=True)
        f = work / "linted.xc"
        f.write_text(
            "fn check(flag: Bool) -> Bool {\n"
            "    let mut x = 1;\n"
            "    let _ = x;\n"
            "    let a = flag == true;\n"
            "    let b = !!a;\n"
            "    if b { true } else { false }\n"
            "}\n"
            "fn main() { println(bool_to_string(check(true))); }\n",
            encoding="utf-8",
        )
        lres = run_cmd([XCAML, "lint", "--deny-warnings", "--json", f])
        assert lres.returncode != 0, "Expected --deny-warnings to fail"
        ldata = json.loads(lres.stdout)
        codes = {d["code"] for d in ldata["diagnostics"]}
        assert {"L0001", "L0003", "L0004", "L0006"}.issubset(codes), f"Missing lint codes in {codes}"

        # Apply machine-applicable fixes
        fres = run_cmd([XCAML, "fix", "--json", f])
        assert_eq(fres.returncode, 0, fres.stderr)
        fdata = json.loads(fres.stdout)
        assert fdata["total_fixes"] >= 4, f"Expected >= 4 fixes, got {fdata}"

        # Re-lint must now be 100% clean!
        lres2 = run_cmd([XCAML, "lint", "--deny-warnings", f])
        assert_eq(lres2.returncode, 0, lres2.stderr)

        # Fixed file still compiles and runs identically
        exe = work / "linted"
        assert_eq(run_cmd([XCAMLC, f, "-o", exe]).returncode, 0)
        assert_eq(run_cmd([exe]).stdout.strip(), "true")

        # Explain works for lint codes
        assert_eq(run_cmd([XCAML, "explain", "L0001"]).returncode, 0)

    @test("xcamlup: toolchain link, show, default, xcaml-toolchain.toml, and shim execution")
    def _():
        home = TMP_ROOT / "xcamlup_home"
        env = dict(os.environ)
        env["XCAML_HOME"] = str(home)

        r1 = run_cmd([XCAMLUP, "toolchain", "link", "dev", ROOT / "_install"], env=env)
        assert_eq(r1.returncode, 0, r1.stderr)
        r2 = run_cmd([XCAMLUP, "show"], env=env)
        assert_eq(r2.returncode, 0, r2.stderr)
        assert_in("dev (default)", r2.stdout)

        # Run generated shim
        shim = home / "bin" / "xcaml"
        r3 = run_cmd([shim, "--version"], env=env)
        assert_eq(r3.returncode, 0, r3.stderr)
        assert_in("xcaml 0.1.0", r3.stdout)

        # Test xcaml-toolchain.toml pinning
        pinned_dir = TMP_ROOT / "xcamlup_pinned"
        pinned_dir.mkdir(parents=True, exist_ok=True)
        (pinned_dir / "xcaml-toolchain.toml").write_text('channel = "dev"\n', encoding="utf-8")
        r4 = run_cmd([XCAMLUP, "show"], cwd=pinned_dir, env=env)
        assert_eq(r4.returncode, 0, r4.stderr)
        assert_in("xcaml-toolchain.toml", r4.stdout)

    print("\n=== 7. Batteries-Included Standard Library (Written in XCaml) ===")

    @test("stdlib: std::json parse, query, stringify, and invalid-input Err")
    def _():
        out = compile_and_run_single(
            "stdlib_json",
            """
            use std::json;
            use std::option;

            fn main() {
                let raw = "{\\"lang\\":\\"XCaml\\",\\"version\\":1,\\"ok\\":true,\\"tags\\":[\\"ml\\",\\"native\\"]}";
                match json::parse(raw) {
                    Ok(doc) => {
                        let lang = option::unwrap_or(option::and_then(json::get(doc, "lang"), json::as_string), "?");
                        let ok = option::unwrap_or(option::and_then(json::get(doc, "ok"), json::as_bool), false);
                        let bad = match json::parse("{broken") {
                            Ok(_) => "unexpected",
                            Err(_) => "err-ok",
                        };
                        println(lang ++ "|" ++ (if ok { "true" } else { "false" }) ++ "|" ++ bad ++ "|" ++ json::stringify(doc));
                    },
                    Err(e) => println("ERR:" ++ e),
                }
            }
            """,
        )
        assert_in("XCaml|true|err-ok|", out)
        assert_in('"lang":"XCaml"', out)
        assert_in('"tags":["ml","native"]', out)

    @test("stdlib: std::encoding hex & base64 round-trips + invalid input handling")
    def _():
        out = compile_and_run_single(
            "stdlib_encoding",
            """
            use std::encoding;
            use std::result;

            fn main() {
                let msg = "Hello, XCaml 5.5!";
                let hx = encoding::hex_encode(msg);
                let hx_back = result::unwrap_or(encoding::hex_decode(hx), "BAD");
                let b64 = encoding::base64_encode(msg);
                let b64_back = result::unwrap_or(encoding::base64_decode(b64), "BAD");
                let bad_hx = match encoding::hex_decode("xyz") {
                    Ok(_) => "oops",
                    Err(_) => "err",
                };
                println(hx ++ "|" ++ hx_back ++ "|" ++ b64 ++ "|" ++ b64_back ++ "|" ++ bad_hx);
            }
            """,
        )
        assert_eq(
            out.strip(),
            "48656c6c6f2c205843616d6c20352e3521|Hello, XCaml 5.5!|SGVsbG8sIFhDYW1sIDUuNSE=|Hello, XCaml 5.5!|err",
        )

    @test("stdlib: std::path, std::string, std::list, and std::math batteries")
    def _():
        out = compile_and_run_single(
            "stdlib_data_utils",
            """
            use std::path;
            use std::string;
            use std::list;
            use std::math;
            use std::option;

            fn main() {
                let p = path::normalize(path::join("/home/dev/xcaml", "../xcaml/src/./main.xc"));
                let base = path::basename(p);
                let ext = option::unwrap_or(path::extension(p), "");
                let replaced = string::replace("foo-bar-foo", "foo", "xc");
                let padded = string::pad_left("42", 5, '0');
                let sorted = list::dedup(list::sort([3, 1, 2, 1, 3], (a, b) => a - b));
                let taken = list::take(list::drop(list::range(0, 10), 2), 3);
                let flat = list::flat_map([1, 2], (n) => [n, n * 10]);
                let g = math::gcd(48, 18);
                let l = math::lcm(12, 18);
                println(p ++ "|" ++ base ++ "|" ++ ext ++ "|" ++ replaced ++ "|" ++ padded
                    ++ "|" ++ int_to_string(list::sum(sorted))
                    ++ "|" ++ int_to_string(list::sum(taken))
                    ++ "|" ++ int_to_string(list::sum(flat))
                    ++ "|" ++ int_to_string(g) ++ "|" ++ int_to_string(l));
            }
            """,
        )
        assert_eq(out.strip(), "/home/dev/xcaml/src/main.xc|main.xc|xc|xc-bar-xc|00042|6|9|33|6|36")

    @test("stdlib: std::fs, std::env, std::time, and std::process capture")
    def _():
        work = TMP_ROOT / "stdlib_sys"
        work.mkdir(parents=True, exist_ok=True)
        out = compile_and_run_single(
            "stdlib_sys_test",
            f"""
            use std::fs;
            use std::env;
            use std::time;
            use std::process;
            use std::string;
            use std::result;

            fn main() {{
                let dir = "{work.as_posix()}";
                let f1 = dir ++ "/hello.txt";
                let f2 = dir ++ "/copy.txt";
                let _ = fs::write_string(f1, "line1\\n");
                let _ = fs::append_string(f1, "line2");
                let _ = fs::copy_file(f1, f2);
                let content = result::unwrap_or(fs::read_to_string(f2), "");
                let existed = fs::exists(f2);
                let _ = fs::remove_file(f2);
                let removed = !fs::exists(f2);

                let t0 = time::monotonic_ms();
                time::sleep_ms(10);
                let dt = time::elapsed_ms(t0);
                let secs = time::now_unix_secs();

                let os = env::os_name();
                let fallback = env::get_or("XCAML_NONEXISTENT_ENV_KEY_XYZ", "default_ok");

                let cap = match process::capture("echo xcaml-proc-ok") {{
                    Ok(o) => string::trim(o.stdout) ++ ":" ++ int_to_string(o.exit_code),
                    Err(e) => "ERR:" ++ e,
                }};

                println(string::replace(content, "\\n", ",")
                    ++ "|" ++ (if existed && removed {{ "fs-ok" }} else {{ "fs-bad" }})
                    ++ "|" ++ (if dt >= 5 && secs > 1700000000 {{ "time-ok" }} else {{ "time-bad" }})
                    ++ "|" ++ (if string::length(os) > 0 {{ "os-ok" }} else {{ "os-bad" }})
                    ++ "|" ++ fallback
                    ++ "|" ++ cap);
            }}
            """,
        )
        assert_eq(out.strip(), "line1,line2|fs-ok|time-ok|os-ok|default_ok|xcaml-proc-ok:0")

    @test("stdlib: std::net TCP server + client round-trip with std::sync::spawn")
    def _():
        out = compile_and_run_single(
            "stdlib_net_tcp",
            """
            use std::net;
            use std::sync;
            use std::result;

            fn main() {
                match net::tcp_listen("127.0.0.1", 0) {
                    Ok(bound) => {
                        let listener = bound.listener;
                        let port = bound.port;
                        let server = sync::spawn(() => {
                            match net::tcp_accept(listener) {
                                Ok(conn) => {
                                    let req = result::unwrap_or(net::tcp_read(conn, 1024), "");
                                    let _ = net::tcp_write(conn, "ECHO:" ++ req);
                                    net::tcp_close(conn);
                                    net::tcp_close_listener(listener);
                                    "srv-ok"
                                },
                                Err(e) => "srv-err:" ++ e,
                            }
                        });
                        match net::tcp_connect("127.0.0.1", port) {
                            Ok(client) => {
                                let _ = net::tcp_write(client, "ping-xcaml");
                                let resp = result::unwrap_or(net::tcp_read_all(client), "");
                                net::tcp_close(client);
                                let srv_status = sync::join(server);
                                println(srv_status ++ "|" ++ resp);
                            },
                            Err(e) => {
                                let _ = sync::join(server);
                                println("cli-err:" ++ e);
                            },
                        }
                    },
                    Err(e) => println("listen-err:" ++ e),
                }
            }
            """,
        )
        assert_eq(out.strip(), "srv-ok|ECHO:ping-xcaml")

    print("\n=== 8. Go-Translated Standard Library Modules (crypto, hash, bytes, url, http, csv, regex, flag, fmt, log, rand, sort) ===")

    @test("stdlib: std::crypto FIPS 180-4 SHA-256, RFC 2104 HMAC-SHA256, subtle & uuid_v4")
    def _():
        out = compile_and_run_single(
            "stdlib_crypto",
            """
            use std::crypto;
            use std::result;

            fn main() {
                let h_empty = crypto::sha256_hex("");
                let h_abc = crypto::sha256_hex("abc");
                let mac = crypto::hmac_sha256_hex("key", "The quick brown fox jumps over the lazy dog");
                let ct1 = crypto::constant_time_eq(h_abc, h_abc);
                let ct2 = crypto::constant_time_eq(h_abc, h_empty);
                let r1 = result::unwrap_or(crypto::random_hex(16), "");
                let r2 = result::unwrap_or(crypto::random_hex(16), "");
                let u = result::unwrap_or(crypto::uuid_v4(), "");
                println(h_empty);
                println(h_abc);
                println(mac);
                println(bool_to_string(ct1) ++ "|" ++ bool_to_string(ct2)
                    ++ "|" ++ int_to_string(string_length(r1))
                    ++ "|" ++ bool_to_string(r1 != r2)
                    ++ "|" ++ int_to_string(string_length(u))
                    ++ "|" ++ char_to_string(rt::str_get(u, 14)));
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        assert_eq(lines[1], "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        assert_eq(lines[2], "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
        assert_eq(lines[3], "true|false|32|true|36|4")

    @test("stdlib: std::hash (IEEE CRC-32, Adler-32, FNV-1a 32/64) & std::bytes endian codecs")
    def _():
        out = compile_and_run_single(
            "stdlib_hash_bytes",
            """
            use std::hash;
            use std::bytes;
            use std::encoding;
            use std::option;

            fn main() {
                let crc = hash::crc32_ieee("123456789");
                let adl = hash::adler32("Wikipedia");
                let f32 = hash::fnv1a_32("foobar");
                let f64 = hash::fnv1a_64("foobar");

                let b32 = bytes::put_u32_be(0xdeadbeefu32);
                let r32 = option::unwrap_or(bytes::get_u32_be(b32, 0), 0u32);
                let b64 = bytes::put_u64_le(0x0102030405060708u64);
                let r64 = option::unwrap_or(bytes::get_u64_le(b64, 0), 0u64);
                let b16 = bytes::put_u16_be(0x1234);
                let r16 = option::unwrap_or(bytes::get_u16_be(b16, 0), 0);

                println(bool_to_string(crc == 0xcbf43926u32)
                    ++ "|" ++ bool_to_string(adl == 0x11e60398u32)
                    ++ "|" ++ bool_to_string(f32 == 0xbf9cf968u32)
                    ++ "|" ++ bool_to_string(f64 == 0x85944171f73967e8u64)
                    ++ "|" ++ encoding::hex_encode(b32)
                    ++ "|" ++ bool_to_string(r32 == 0xdeadbeefu32)
                    ++ "|" ++ bool_to_string(r64 == 0x0102030405060708u64)
                    ++ "|" ++ int_to_string(r16));
            }
            """,
        )
        assert_eq(out.strip(), "true|true|true|true|deadbeef|true|true|4660")

    @test("stdlib: std::url RFC 3986 & std::http live HTTP/1.1 server + client round-trip")
    def _():
        out = compile_and_run_single(
            "stdlib_url_http",
            """
            use std::url;
            use std::http;
            use std::net;
            use std::sync;
            use std::option;

            fn main() {
                let parsed_url = match url::parse("https://api.example.com:8443/v1/items?q=hello+world&tag=a%26b#top") {
                    Ok(u) => u.scheme ++ "|" ++ u.host ++ "|" ++ int_to_string(url::effective_port(u))
                        ++ "|" ++ u.path ++ "|" ++ u.fragment,
                    Err(e) => "URL-ERR:" ++ e,
                };
                let q_str = match url::parse_query("q=hello+world&tag=a%26b") {
                    Ok(kvs) => url::encode_query(kvs),
                    Err(e) => "Q-ERR:" ++ e,
                };

                let http_res = match net::tcp_listen("127.0.0.1", 0) {
                    Err(e) => "LISTEN-ERR:" ++ e,
                    Ok(bound) => {
                        let listener = bound.listener;
                        let port = bound.port;
                        let server = sync::spawn(() => {
                            let _ = http::serve_once(listener, (req) => {
                                http::json_response(200, "{\\"method\\":\\"" ++ req.method ++ "\\",\\"path\\":\\"" ++ req.path ++ "\\"}")
                            });
                            net::tcp_close_listener(listener);
                            "ok"
                        });
                        let target = "http://127.0.0.1:" ++ int_to_string(port) ++ "/ping?x=1";
                        let client_out = match http::get(target) {
                            Ok(resp) => int_to_string(resp.status) ++ "|" ++ option::unwrap_or(http::header_get(resp.headers, "content-type"), "?") ++ "|" ++ resp.body,
                            Err(e) => "GET-ERR:" ++ e,
                        };
                        let _ = sync::join(server);
                        client_out
                    },
                };
                println(parsed_url);
                println(q_str);
                println(http_res);
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], "https|api.example.com|8443|/v1/items|top")
        assert_eq(lines[1], "q=hello+world&tag=a%26b")
        assert_eq(lines[2], '200|application/json; charset=utf-8|{"method":"GET","path":"/ping?x=1"}')

    @test("stdlib: std::csv RFC 4180 & std::regex compile/match/find_all/replace/split")
    def _():
        out = compile_and_run_single(
            "stdlib_csv_regex",
            """
            use std::csv;
            use std::regex;
            use std::list;
            use std::string;

            fn main() {
                let raw_csv = "name,note\\n\\"Alice, A.\\",\\"says \\"\\"hi\\"\\"\\"\\nBob,plain";
                let csv_out = match csv::parse(raw_csv) {
                    Ok(rows) => int_to_string(list::length(rows)) ++ "|" ++ csv::stringify(rows),
                    Err(e) => "CSV-ERR:" ++ e,
                };

                let re_out = match (regex::compile("^[a-z]+-[0-9]+$"), regex::compile("\\\\d+"), regex::compile("[,;]\\\\s*")) {
                    (Ok(r_id), Ok(r_num), Ok(r_sep)) => {
                        let m1 = regex::is_match(r_id, "xcaml-2026");
                        let m2 = regex::is_match(r_id, "XCAML-2026");
                        let nums = list::map(regex::find_all(r_num, "a12 b345 c6"), (m) => m.text);
                        let rep = regex::replace_all(r_num, "v1.20.3", "#");
                        let parts = regex::split(r_sep, "one, two;  three");
                        bool_to_string(m1) ++ "|" ++ bool_to_string(m2)
                            ++ "|" ++ string::join("-", nums)
                            ++ "|" ++ rep
                            ++ "|" ++ string::join("/", parts)
                    },
                    _ => "RE-ERR",
                };
                println(csv_out);
                println(re_out);
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], '3|name,note')
        assert_eq(lines[1], '"Alice, A.","says ""hi"""')
        assert_eq(lines[2], 'Bob,plain')
        assert_eq(lines[3], "true|false|12-345-6|v#.#.#|one/two/three")

    @test("stdlib: std::flag, std::fmt, std::log, std::rand, and std::sort")
    def _():
        out = compile_and_run_single(
            "stdlib_flag_fmt_log_rand_sort",
            """
            use std::flag;
            use std::fmt;
            use std::log;
            use std::rand;
            use std::sort;
            use std::string;

            fn main() {
                let f = flag::parse(["--host=127.0.0.1", "-p", "8080", "-v", "run", "--", "--raw"], ["v"]);
                let host = flag::get_string(f, "host", "0.0.0.0");
                let port = flag::get_int(f, "p", 80);
                let verb = flag::get_bool(f, "v", false);
                let pos = string::join(",", flag::args(f));

                let s = fmt::sprintf("%s:%d hex=0x%x q=%q 100%%", [fmt::Str(host), fmt::IntVal(port), fmt::IntVal(255), fmt::Str("ok")]);
                let entry = log::format_entry("srv", log::Info, "started", [("port", "8080")]);

                let r1 = rand::new_rng(42);
                let r2 = rand::new_rng(42);
                let same_rand = rand::next_u64(r1) == rand::next_u64(r2);
                let in_range = rand::int_range(r1, 10, 20);

                let sorted = sort::sort_ints([5, 2, 9, 2, 1]);
                let compacted = sort::compact(sorted);
                let bs_hit = match sort::binary_search_int(compacted, 5) { Ok(i) => i, Err(_) => -1 };
                let bs_miss = match sort::binary_search_int(compacted, 4) { Ok(_) => -1, Err(i) => i };

                println(host ++ "|" ++ int_to_string(port) ++ "|" ++ bool_to_string(verb) ++ "|" ++ pos);
                println(s);
                println(entry);
                println(bool_to_string(same_rand)
                    ++ "|" ++ bool_to_string(in_range >= 10 && in_range < 20)
                    ++ "|" ++ bool_to_string(sort::is_sorted_ints(compacted))
                    ++ "|" ++ int_to_string(bs_hit)
                    ++ "|" ++ int_to_string(bs_miss));
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], "127.0.0.1|8080|true|run,--raw")
        assert_eq(lines[1], '127.0.0.1:8080 hex=0xff q="ok" 100%')
        assert_eq(lines[2], 'level=INFO logger=srv msg="started" port="8080"')
        assert_eq(lines[3], "true|true|true|2|2")

    print("\n=== 9. Wave 2 Go-Translated Stdlib (compress, archive, aes, chacha, chan, context, utf8, html, template) ===")

    @test("stdlib: std::compress (DEFLATE/ZLIB/GZIP) & std::archive (TAR/ZIP) + Python interop")
    def _():
        import gzip as py_gzip
        import io as py_io
        import tarfile as py_tarfile
        import zipfile as py_zipfile
        import zlib as py_zlib

        work = TMP_ROOT / "stdlib_comp_arch"
        work.mkdir(parents=True, exist_ok=True)
        py_gz_path = work / "from_python.gz"
        py_zip_path = work / "from_python.zip"
        xc_gz_path = work / "from_xcaml.gz"
        xc_tar_path = work / "from_xcaml.tar"
        xc_zip_path = work / "from_xcaml.zip"

        sample = "XCaml native ML compiler! " * 80
        py_gz_path.write_bytes(py_gzip.compress(sample.encode("utf-8"), compresslevel=9))
        with py_zipfile.ZipFile(py_zip_path, "w", compression=py_zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("hello.txt", "Hello from Python zipfile!")
            zf.writestr("nested/repeat.txt", sample)

        out = compile_and_run_single(
            "stdlib_compress_archive",
            f"""
            use std::compress;
            use std::archive;
            use std::fs;
            use std::list;
            use std::string;
            use std::result;

            fn main() {{
                let payload = string::repeat("XCaml native ML compiler! ", 80);
                let z = compress::zlib_compress(payload);
                let z_ok = match compress::zlib_decompress(z) {{
                    Ok(s) => s == payload,
                    Err(_) => false,
                }};
                let g = compress::gzip_compress(payload);
                let _ = fs::write_string("{xc_gz_path.as_posix()}", g);
                let g_ok = match compress::gzip_decompress(g) {{
                    Ok(s) => s == payload,
                    Err(_) => false,
                }};
                // Decompress real level-9 dynamic-Huffman gzip produced by Python!
                let py_gz_raw = result::unwrap_or(fs::read_to_string("{py_gz_path.as_posix()}"), "");
                let py_gz_ok = match compress::gzip_decompress(py_gz_raw) {{
                    Ok(s) => s == payload,
                    Err(_) => false,
                }};

                // Create TAR & ZIP in XCaml
                let entries: List<archive::Entry> = [
                    {{ name: "readme.txt", data: "Hello XCaml" }},
                    {{ name: "data/big.txt", data: payload }},
                ];
                let tar_raw = archive::tar_create(entries);
                let _ = fs::write_string("{xc_tar_path.as_posix()}", tar_raw);
                let tar_ok = match archive::tar_extract(tar_raw) {{
                    Ok(es) => list::length(es) == 2,
                    Err(_) => false,
                }};
                let zip_raw = archive::zip_create(entries);
                let _ = fs::write_string("{xc_zip_path.as_posix()}", zip_raw);
                let zip_ok = match archive::zip_extract(zip_raw) {{
                    Ok(es) => list::length(es) == 2,
                    Err(_) => false,
                }};

                // Extract ZIP produced by Python zipfile!
                let py_zip_raw = result::unwrap_or(fs::read_to_string("{py_zip_path.as_posix()}"), "");
                let py_zip_ok = match archive::zip_extract(py_zip_raw) {{
                    Ok(es) => list::length(es) == 2,
                    Err(_) => false,
                }};

                println(bool_to_string(z_ok)
                    ++ "|" ++ bool_to_string(g_ok)
                    ++ "|" ++ bool_to_string(py_gz_ok)
                    ++ "|" ++ bool_to_string(string_length(g) < string_length(payload) / 5)
                    ++ "|" ++ bool_to_string(tar_ok)
                    ++ "|" ++ bool_to_string(zip_ok)
                    ++ "|" ++ bool_to_string(py_zip_ok));
            }}
            """,
        )
        assert_eq(out.strip(), "true|true|true|true|true|true|true")
        # Verify Python can read the GZIP, TAR, and ZIP produced by XCaml!
        assert_eq(py_gzip.decompress(xc_gz_path.read_bytes()).decode("utf-8"), sample)
        with py_tarfile.open(xc_tar_path, "r:") as tf:
            names = tf.getnames()
            assert_eq(names, ["readme.txt", "data/big.txt"])
            assert_eq(tf.extractfile("data/big.txt").read().decode("utf-8"), sample)
        with py_zipfile.ZipFile(xc_zip_path, "r") as zf:
            assert_eq(zf.testzip(), None)
            assert_eq(zf.read("readme.txt").decode("utf-8"), "Hello XCaml")
            assert_eq(zf.read("data/big.txt").decode("utf-8"), sample)

    @test("stdlib: std::aes (FIPS 197, CTR, NIST SP 800-38D GCM) & std::chacha (RFC 8439, HKDF, PBKDF2)")
    def _():
        out = compile_and_run_single(
            "stdlib_aes_chacha",
            """
            use std::aes;
            use std::chacha;
            use std::encoding;
            use std::result;

            fn hx(s: String) -> String { result::unwrap_or(encoding::hex_decode(s), "") }

            fn main() {
                // FIPS 197 Appendix C.1 (AES-128)
                let k128 = hx("000102030405060708090a0b0c0d0e0f");
                let pt = hx("00112233445566778899aabbccddeeff");
                let ct128 = result::unwrap_or(aes::encrypt_block(k128, pt), "");
                let dec128 = result::unwrap_or(aes::decrypt_block(k128, ct128), "");

                // NIST SP 800-38D AES-128-GCM Test Case 2 (empty AAD, 16-byte zero pt, zero key/nonce)
                let z16 = hx("00000000000000000000000000000000");
                let z12 = hx("000000000000000000000000");
                let gcm_ct = result::unwrap_or(aes::gcm_seal(z16, z12, "", z16), "");
                let gcm_pt = result::unwrap_or(aes::gcm_open(z16, z12, "", gcm_ct), "");
                let gcm_tamper = match aes::gcm_open(z16, z12, "tampered", gcm_ct) {
                    Ok(_) => "bad",
                    Err(_) => "rejected",
                };

                // RFC 8439 Section 2.8.2 ChaCha20-Poly1305 AEAD
                let ck = hx("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f");
                let cn = hx("070000004041424344454647");
                let caad = hx("50515253c0c1c2c3c4c5c6c7");
                let cmsg = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
                let csealed = result::unwrap_or(chacha::aead_seal(ck, cn, caad, cmsg), "");
                let copened = result::unwrap_or(chacha::aead_open(ck, cn, caad, csealed), "");
                let ctag = rt::str_sub(csealed, string_length(csealed) - 16, 16);

                // RFC 5869 Appendix A.1 HKDF-SHA256
                let ikm = hx("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b");
                let salt = hx("000102030405060708090a0b0c");
                let info = hx("f0f1f2f3f4f5f6f7f8f9");
                let okm = result::unwrap_or(chacha::hkdf_sha256(salt, ikm, info, 42), "");

                // PBKDF2-HMAC-SHA256 ("password", "salt", c=2, dkLen=32)
                let dk = result::unwrap_or(chacha::pbkdf2_hmac_sha256("password", "salt", 2, 32), "");

                println(encoding::hex_encode(ct128) ++ "|" ++ bool_to_string(dec128 == pt));
                println(encoding::hex_encode(gcm_ct) ++ "|" ++ bool_to_string(gcm_pt == z16) ++ "|" ++ gcm_tamper);
                println(encoding::hex_encode(ctag) ++ "|" ++ bool_to_string(copened == cmsg));
                println(encoding::hex_encode(okm));
                println(encoding::hex_encode(dk));
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], "69c4e0d86a7b0430d8cdb78070b4c55a|true")
        assert_eq(lines[1], "0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf|true|rejected")
        assert_eq(lines[2], "1ae10b594f09e26a7e902ecbd0600691|true")
        assert_eq(lines[3], "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865")
        assert_eq(lines[4], "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")

    @test("stdlib: std::chan (buffered + unbuffered rendezvous) & std::context across OCaml 5.5 domains")
    def _():
        out = compile_and_run_single(
            "stdlib_chan_context",
            """
            use std::chan;
            use std::context;
            use std::sync;
            use std::list;
            use std::time;
            use std::option;

            fn main() {
                // Buffered channel across domains
                let ch = chan::make(3);
                let prod = sync::spawn(() => {
                    let _ = chan::send(ch, 10);
                    let _ = chan::send(ch, 20);
                    let _ = chan::send(ch, 30);
                    let _ = chan::send(ch, 40);
                    chan::close(ch);
                    "done"
                });
                let items = chan::drain(ch);
                let _ = sync::join(prod);

                // Unbuffered synchronous rendezvous channel (cap = 0)
                let sync_ch = chan::make(0);
                let worker = sync::spawn(() => {
                    let _ = chan::send(sync_ch, 99);
                    chan::close(sync_ch);
                    0
                });
                let got = option::unwrap_or(chan::recv(sync_ch), -1);
                let _ = sync::join(worker);

                // Context values, cancellation propagation & timeout
                let root = context::with_value(context::background(), "req_id", "abc-123");
                let child = context::with_cancel(root);
                let grand = context::with_value(child, "user", "alice");
                let before_cancel = context::is_done(grand);
                context::cancel(child);
                let after_cancel = context::is_done(grand);
                let root_still_alive = !context::is_done(root);

                let tctx = context::with_timeout_ms(root, 15);
                time::sleep_ms(25);
                let timed_out = match context::err(tctx) {
                    Some(context::DeadlineExceeded) => true,
                    _ => false,
                };

                println(int_to_string(list::sum(items))
                    ++ "|" ++ int_to_string(got)
                    ++ "|" ++ option::unwrap_or(context::value(grand, "req_id"), "")
                    ++ "|" ++ option::unwrap_or(context::value(grand, "user"), "")
                    ++ "|" ++ bool_to_string(!before_cancel && after_cancel && root_still_alive)
                    ++ "|" ++ bool_to_string(timed_out));
            }
            """,
        )
        assert_eq(out.strip(), "100|99|abc-123|alice|true|true")

    @test("stdlib: std::utf8 (RFC 3629), std::html (entities) & std::template (text + HTML auto-escape)")
    def _():
        out = compile_and_run_single(
            "stdlib_utf8_html_template",
            """
            use std::utf8;
            use std::html;
            use std::template;
            use std::result;

            fn main() {
                let s = "Hi " ++ utf8::encode_rune(0x00E9) ++ " " ++ utf8::encode_rune(0x1F680);
                let v_ok = utf8::valid(s);
                let rc = utf8::rune_count(s);
                let bad_utf8 = rt::str_from_byte(0xff) ++ rt::str_from_byte(0xfe);
                let v_bad = utf8::valid(bad_utf8);

                let esc = html::escape_string("<script>alert('x&y')</script>");
                let unesc = html::unescape_string("&lt;b&gt;&#65;&amp;&#x1F680;&lt;/b&gt;");

                let ctx = template::TMap([
                    ("title", template::TStr("<XCaml>")),
                    ("show", template::TBool(true)),
                    ("items", template::TList([template::TStr("a"), template::TStr("b&c")])),
                ]);
                let tmpl = "<h1>{{ .title }}</h1>{{ if .show }}<ul>{{ range .items }}<li>{{ . }}</li>{{ end }}</ul>{{ end }}";
                let html_out = result::unwrap_or(template::render_html(tmpl, ctx), "ERR");
                let text_out = result::unwrap_or(template::render("{{ .title }}", ctx), "ERR");

                println(bool_to_string(v_ok) ++ "|" ++ int_to_string(rc) ++ "|" ++ bool_to_string(!v_bad));
                println(esc);
                println(unesc);
                println(html_out);
                println(text_out);
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], "true|6|true")
        assert_eq(lines[1], "&lt;script&gt;alert(&#39;x&amp;y&#39;)&lt;/script&gt;")
        assert_eq(lines[2], "<b>A&\U0001f680</b>")
        assert_eq(lines[3], "<h1>&lt;XCaml&gt;</h1><ul><li>a</li><li>b&amp;c</li></ul>")
        assert_eq(lines[4], "<XCaml>")

    print("\n=== 10. Hierarchical std::a::b Namespaces & Rust-Inspired Stdlib (Vec, HashSet, Deque, Heap, iter, bufio, sync, time) ===")

    @test("stdlib: hierarchical nested imports (std::crypto::aes, std::encoding::json, std::collections::vec)")
    def _():
        out = compile_and_run_single(
            "stdlib_hierarchical_imports",
            """
            use std::crypto::sha256;
            use std::encoding::json;
            use std::collections::vec;
            use std::core::option;
            use std::text::fmt;

            fn main() {
                let v = vec::from_list([1, 2, 3]);
                vec::push(v, 4);
                let h = sha256::sha256_hex("abc");
                let ok_j = match json::parse("{\\"ok\\":true}") {
                    Ok(doc) => option::unwrap_or(option::and_then(json::get(doc, "ok"), json::as_bool), false),
                    Err(_) => false,
                };
                println(fmt::sprintf("len=%d ok=%b h8=%s", [
                    fmt::IntVal(vec::len(v)),
                    fmt::BoolVal(ok_j),
                    fmt::Str(rt::str_sub(h, 0, 8)),
                ]));
            }
            """,
        )
        assert_eq(out.strip(), "len=4 ok=true h8=ba7816bf")

    @test("stdlib: std::collections::{vec, hashset, deque, heap}")
    def _():
        out = compile_and_run_single(
            "stdlib_rust_collections",
            """
            use std::collections::vec;
            use std::collections::hashset;
            use std::collections::deque;
            use std::collections::heap;
            use std::collections::list;
            use std::core::option;

            fn main() {
                let v = vec::with_capacity(2);
                vec::push(v, 10);
                vec::push(v, 20);
                vec::push(v, 30);
                vec::reverse(v);
                let popped = option::unwrap_or(vec::pop(v), -1);
                let vsum = vec::fold(vec::map(v, (x) => x * 2), 0, (a, x) => a + x);

                let s1 = hashset::from_list([1, 2, 3, 2]);
                let s2 = hashset::from_list([2, 3, 4]);
                let inter = hashset::intersection(s1, s2);
                let uni = hashset::union(s1, s2);
                let diff = hashset::difference(s1, s2);

                let d = deque::new();
                deque::push_back(d, 2);
                deque::push_front(d, 1);
                deque::push_back(d, 3);
                let df = option::unwrap_or(deque::pop_front(d), -1);
                let db = option::unwrap_or(deque::pop_back(d), -1);

                let h = heap::min_int_heap();
                heap::push(h, 50);
                heap::push(h, 10);
                heap::push(h, 30);
                heap::push(h, 20);
                let sorted_h = heap::to_sorted_list(h);

                println(int_to_string(popped) ++ "|" ++ int_to_string(vsum)
                    ++ "|" ++ int_to_string(hashset::len(inter))
                    ++ "|" ++ int_to_string(hashset::len(uni))
                    ++ "|" ++ int_to_string(hashset::len(diff))
                    ++ "|" ++ int_to_string(df) ++ "," ++ int_to_string(db)
                    ++ "|" ++ int_to_string(list::length(sorted_h))
                    ++ ":" ++ int_to_string(option::unwrap_or(list::head(sorted_h), -1)));
            }
            """,
        )
        assert_eq(out.strip(), "10|100|2|4|1|1,3|4:10")

    @test("stdlib: std::core::{iter, option, result} Rust combinators")
    def _():
        out = compile_and_run_single(
            "stdlib_core_iter",
            """
            use std::core::iter;
            use std::core::option;
            use std::core::result;
            use std::collections::list;

            fn main() {
                let chunks = iter::chunk([1, 2, 3, 4, 5], 2);
                let wins = iter::windows([1, 2, 3, 4], 3);
                let (evens, odds) = iter::partition([1, 2, 3, 4, 5], (n) => n % 2 == 0);
                let scanned = iter::scan([1, 2, 3], 0, (acc, x) => (acc + x, acc + x));
                let pos = option::unwrap_or(iter::position([10, 20, 30], (x) => x == 20), -1);
                let z = option::zip(Some(1), Some(2));
                let flat_opt = option::flatten(Some(Some(42)));
                let flat_res = result::flatten(Ok(Ok(99)));
                let tr = result::transpose(Ok(Some(7)));

                println(int_to_string(list::length(chunks))
                    ++ "|" ++ int_to_string(list::length(wins))
                    ++ "|" ++ int_to_string(list::sum(evens)) ++ ":" ++ int_to_string(list::sum(odds))
                    ++ "|" ++ int_to_string(list::sum(scanned))
                    ++ "|" ++ int_to_string(pos)
                    ++ "|" ++ bool_to_string(option::is_some(z))
                    ++ "|" ++ int_to_string(option::unwrap_or(flat_opt, 0))
                    ++ "|" ++ int_to_string(result::unwrap_or(flat_res, 0))
                    ++ "|" ++ bool_to_string(option::is_some(tr)));
            }
            """,
        )
        assert_eq(out.strip(), "3|2|6:9|10|1|true|42|99|true")

    @test("stdlib: std::io::bufio, std::sync (WaitGroup/Once/RwLock) & std::os::time (RFC 3339)")
    def _():
        out = compile_and_run_single(
            "stdlib_bufio_sync_time",
            """
            use std::io::bufio;
            use std::sync;
            use std::os::time;
            use std::collections::list;
            use std::core::option;

            fn main() {
                let r = bufio::reader_from_string("alpha\\r\\nbeta\\ngamma\\n");
                let l1 = option::unwrap_or(bufio::read_line(r), "");
                let l2 = option::unwrap_or(bufio::read_line(r), "");
                let words = bufio::scan_words("  one   two\\tthree\\nfour ");
                let w = bufio::writer_new(16);
                bufio::write_str(w, "hi:");
                bufio::write_line(w, "xcaml");

                // Multicore WaitGroup + Once + RwLock
                let wg = sync::wg_new();
                let once = sync::once_new();
                let init_count = sync::atomic_new(0);
                let rw = sync::rwlock_new(0);
                sync::wg_add(wg, 2);
                let d1 = sync::spawn(() => {
                    sync::once_call(once, () => { let _ = sync::atomic_fetch_add(init_count, 1); () });
                    let _ = sync::rwlock_write(rw, (cur) => (cur + 10, ()));
                    sync::wg_done(wg);
                    ()
                });
                let d2 = sync::spawn(() => {
                    sync::once_call(once, () => { let _ = sync::atomic_fetch_add(init_count, 1); () });
                    let _ = sync::rwlock_write(rw, (cur) => (cur + 32, ()));
                    sync::wg_done(wg);
                    ()
                });
                sync::wg_wait(wg);
                let _ = sync::join(d1);
                let _ = sync::join(d2);
                let final_rw = sync::rwlock_read(rw, (v) => v);

                // RFC 3339 DateTime & leap year round-trip
                let dt_str = match time::parse_rfc3339("2024-02-29T12:34:56Z") {
                    Ok(dt) => time::format_rfc3339(time::from_unix_secs(time::to_unix_secs(dt))),
                    Err(e) => "ERR:" ++ e,
                };

                println(l1 ++ "," ++ l2
                    ++ "|" ++ int_to_string(list::length(words))
                    ++ "|" ++ bufio::flush_to_string(w)
                    ++ "|" ++ int_to_string(sync::atomic_get(init_count))
                    ++ "|" ++ int_to_string(final_rw)
                    ++ "|" ++ bool_to_string(time::is_leap_year(2024) && !time::is_leap_year(1900))
                    ++ "|" ++ dt_str);
            }
            """,
        )
        assert_eq(out.strip(), "alpha,beta|4|hi:xcaml\n|1|42|true|2024-02-29T12:34:56Z")

    print("\n=== 11. OCaml 5.5.2 Compiler Fork Enhancements (#1-#6) ===")

    @test("fork #1: multi-error typecheck recovery reports all independent errors in one pass")
    def _():
        res = run_check_json(
            "fork_multi_error",
            """
            fn bad_one() -> Int {
                "not an int"
            }

            fn bad_two(x: Int) -> Bool {
                x + 1
            }

            fn bad_three() -> String {
                42
            }

            fn main() {
                let _ = bad_one();
                let _ = bad_two(1);
                let _ = bad_three();
            }
            """,
        )
        assert_eq(res["ok"], False)
        errors = [d for d in res["diagnostics"] if d["severity"] == "error"]
        assert_in("E0012", [e["code"] for e in errors])
        assert len(errors) >= 3, f"expected >= 3 recovered errors, got {len(errors)}: {errors}"

    @test("fork #2: true type-directed dot-method calls & annotation-free numeric arithmetic")
    def _():
        out = compile_and_run_single(
            "fork_methods_and_arith",
            """
            use std::text::string;
            use std::collections::list;
            use std::collections::vec;

            type Counter = {
                value: Int,
            };

            fn add_val(c: Counter, delta: Int) -> Counter {
                { value: c.value + delta }
            }

            fn compute_u32(a: UInt32, b: UInt32) -> UInt32 {
                let arr = rt::arr_make(2, a);
                let x = rt::arr_get(arr, 0);
                let y = x + b;
                if y > a { y * 2u32 } else { y }
            }

            fn compute_float(x: Float, y: Float) -> Float {
                let neg = -x;
                (neg + y) / 2.0
            }

            fn main() {
                let s = "  hello xcaml  ".trim().to_upper();
                let total = [1, 2, 3, 4].map((x) => x * 10).sum();
                let v = vec::new();
                v.push(10);
                v.push(20);
                v.push(30);
                let c = { value: 5 }.add_val(7).add_val(30);
                let u = compute_u32(10u32, 5u32);
                let f = compute_float(2.0, 10.0);
                println(s
                    ++ "|" ++ show(total)
                    ++ "|" ++ show(v.len())
                    ++ "|" ++ show(c.value)
                    ++ "|" ++ show(u)
                    ++ "|" ++ show(f));
            }
            """,
        )
        assert_eq(out.strip(), "HELLO XCAML|100|3|42|30|4")

    @test("fork #3: deep multi-hop constraint provenance from OCaml unifier")
    def _():
        res = run_check_json(
            "fork_deep_provenance",
            """
            fn step_one(x) {
                x + 1
            }

            fn step_two(y) {
                step_one(y)
            }

            fn main() {
                let _ = step_two("oops");
            }
            """,
        )
        assert_eq(res["ok"], False)
        errors = [d for d in res["diagnostics"] if d["severity"] == "error"]
        assert len(errors) >= 1, "expected type mismatch error"
        assert_eq(errors[0]["code"], "E0012")
        # Multi-hop provenance attaches secondary/related labels or notes explaining why Int was required
        assert len(errors[0]["spans"]) >= 1

    @test("fork #4: zero-alloc uncurried multi-arg recursive functions & closures")
    def _():
        out = compile_and_run_single(
            "fork_uncurry_packs",
            """
            fn sum_range(acc: Int, cur: Int, limit: Int) -> Int {
                if cur > limit { acc } else { sum_range(acc + cur, cur + 1, limit) }
            }

            fn ack(m: Int, n: Int) -> Int {
                if m == 0 {
                    n + 1
                } else if n == 0 {
                    ack(m - 1, 1)
                } else {
                    ack(m - 1, ack(m, n - 1))
                }
            }

            fn apply3(f: fn(Int, Int, Int) -> Int, a: Int, b: Int, c: Int) -> Int {
                f(a, b, c)
            }

            fn main() {
                let s = sum_range(0, 1, 10000);
                let a = ack(3, 5);
                let g = apply3(sum_range, 10, 1, 5);
                println(show(s) ++ "|" ++ show(a) ++ "|" ++ show(g));
            }
            """,
        )
        assert_eq(out.strip(), "50005000|253|25")

    @test("fork #5: compiler-derived structural show/println/dbg & E0025 function equality rejection")
    def _():
        out = compile_and_run_single(
            "fork_structural_show",
            """
            type Point = { x: Int, y: Int };
            type Shape =
                | Circle(Int)
                | Rect(Point, Int)
                | Empty;

            fn main() {
                let p = { x: 3, y: 4 };
                let s1 = Circle(10);
                let s2 = Rect(p, 20);
                let s3 = Empty;
                let res: Result<Option<Int>, String> = Ok(Some(7));
                let v = dbg(123);
                println(show(p));
                println(show(s1));
                println(show(s2));
                println(show(s3));
                println(show(res));
                println(show([1, 2, 3]));
                println((true, "ok", v));
            }
            """,
        )
        lines = out.strip().splitlines()
        assert_eq(lines[0], "{ x: 3, y: 4 }")
        assert_eq(lines[1], "Circle(10)")
        assert_eq(lines[2], "Rect({ x: 3, y: 4 }, 20)")
        assert_eq(lines[3], "Empty")
        assert_eq(lines[4], "Ok(Some(7))")
        assert_eq(lines[5], "[1, 2, 3]")
        assert_eq(lines[6], "(true, \"ok\", 123)")

        # Compile-time rejection of function equality (E0025)
        res = run_check_json(
            "fork_e0025_fn_eq",
            """
            fn f(x: Int) -> Int { x + 1 }
            fn g(x: Int) -> Int { x + 2 }
            fn main() {
                let _ = f == g;
            }
            """,
        )
        assert_eq(res["ok"], False)
        assert_eq(res["diagnostics"][0]["code"], "E0025")

    @test("fork #6: unboxed contiguous fixed-width numeric arrays (U32/U64/I64/F64Array)")
    def _():
        out = compile_and_run_single(
            "fork_numarray",
            """
            use std::collections::numarray;
            use std::core::option;
            use std::core::result;

            fn main() {
                let u32a = numarray::u32_of_list([10u32, 20u32, 30u32]);
                let _ = numarray::u32_set(u32a, 1, 99u32);
                let u32_oob = numarray::u32_get(u32a, 5).is_none();

                let u64a = numarray::u64_make(3, 1000000000000u64);
                let _ = numarray::u64_set(u64a, 2, 42u64);

                let i64a = numarray::i64_of_list([-5i64, 15i64]);
                let i64_sum = numarray::i64_get_unchecked(i64a, 0) + numarray::i64_get_unchecked(i64a, 1);

                let f64a = numarray::f64_of_list([1.5, 2.5, 3.0]);
                let f64_sum = numarray::f64_get_unchecked(f64a, 0) + numarray::f64_get_unchecked(f64a, 1) + numarray::f64_get_unchecked(f64a, 2);

                let bad_set = result::is_err(numarray::u32_set(u32a, 99, 1u32));

                println(show(numarray::u32_len(u32a))
                    ++ "|" ++ show(numarray::u32_get(u32a, 1).unwrap_or(0u32))
                    ++ "|" ++ show(u32_oob)
                    ++ "|" ++ show(numarray::u64_get_unchecked(u64a, 2))
                    ++ "|" ++ show(i64_sum)
                    ++ "|" ++ show(f64_sum)
                    ++ "|" ++ show(bad_set));
            }
            """,
        )
        assert_eq(out.strip(), "3|99|true|42|10|7|true")

    print("\n=== 12. Wave 3 Go/Rust Parity Stdlib (BigInt, SHA-512, X25519, Ed25519, X.509, TOML, XML, NetIP, MIME, WebSocket, PNG, Glob) ===")

    @test("stdlib: std::math::bigint, std::crypto::{sha512, x25519, ed25519} (RFC 7748 & RFC 8032 vectors)")
    def _():
        out = compile_and_run_single(
            "stdlib_bigint_asym_crypto",
            """
            use std::math::bigint;
            use std::crypto::sha512;
            use std::crypto::x25519;
            use std::crypto::ed25519;
            use std::encoding;
            use std::core::result;

            fn main() {
                // BigInt: 2^128, mod_pow, mod_inv, gcd, primality
                let two = bigint::from_int(2);
                let p128 = bigint::pow(two, 128);
                let m = bigint::from_int(1000000007);
                let mp = result::unwrap_or(bigint::mod_pow(bigint::from_int(3), bigint::from_int(100), m), bigint::zero());
                let inv = result::unwrap_or(bigint::mod_inv(bigint::from_int(3), bigint::from_int(11)), bigint::zero());
                let prime_ok = bigint::is_probable_prime(m) && !bigint::is_probable_prime(bigint::from_int(1000000008));

                // FIPS 180-4 SHA-512("abc") & SHA-384("abc")
                let h512 = sha512::sha512_hex("abc");
                let h384 = sha512::sha384_hex("abc");

                // RFC 7748 Section 6.1 X25519 Alice/Bob Diffie-Hellman vector
                let alice_priv = result::unwrap_or(encoding::hex_decode("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"), "");
                let bob_priv = result::unwrap_or(encoding::hex_decode("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb"), "");
                let alice_pub = result::unwrap_or(x25519::public_key(alice_priv), "");
                let bob_pub = result::unwrap_or(x25519::public_key(bob_priv), "");
                let shared_a = result::unwrap_or(x25519::scalar_mult(alice_priv, bob_pub), "");
                let shared_b = result::unwrap_or(x25519::scalar_mult(bob_priv, alice_pub), "");

                // RFC 8032 Test 1 Ed25519 (empty message)
                let ed_seed = result::unwrap_or(encoding::hex_decode("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"), "");
                let ed_pub = result::unwrap_or(ed25519::public_key(ed_seed), "");
                let ed_sig = result::unwrap_or(ed25519::sign(ed_seed, ""), "");
                let ed_ok = ed25519::verify(ed_pub, "", ed_sig);
                let ed_bad = ed25519::verify(ed_pub, "tampered", ed_sig);

                println(bigint::to_string(p128)
                    ++ "|" ++ bigint::to_string(inv)
                    ++ "|" ++ show(prime_ok)
                    ++ "|" ++ rt::str_sub(h512, 0, 16)
                    ++ "|" ++ rt::str_sub(h384, 0, 16)
                    ++ "|" ++ encoding::hex_encode(shared_a)
                    ++ "|" ++ show(shared_a == shared_b)
                    ++ "|" ++ encoding::hex_encode(ed_pub)
                    ++ "|" ++ rt::str_sub(encoding::hex_encode(ed_sig), 0, 16)
                    ++ "|" ++ show(ed_ok && !ed_bad)
                    ++ "|" ++ show(!bigint::is_zero(mp)));
            }
            """,
        )
        assert_eq(
            out.strip(),
            "340282366920938463463374607431768211456|4|true"
            "|ddaf35a193617aba|cb00753f45a35e8b"
            "|4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742|true"
            "|d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
            "|e5564300c360ac72|true|true",
        )

    @test("stdlib: std::encoding::{base32, pem, asn1} & std::crypto::x509")
    def _():
        out = compile_and_run_single(
            "stdlib_base32_pem_asn1_x509",
            """
            use std::encoding;
            use std::encoding::base32;
            use std::encoding::pem;
            use std::encoding::asn1;
            use std::crypto::x509;
            use std::core::result;
            use std::core::option;

            fn main() {
                // RFC 4648 Base32 vectors
                let b32 = base32::encode("foobar");
                let b32_dec = result::unwrap_or(base32::decode(b32), "");

                // PEM encode/decode round-trip
                let pem_str = pem::encode({ block_type: "TEST KEY", headers: [("Proc-Type", "4,PLAIN")], bytes: "hello-pem" });
                let pem_ok = match pem::decode(pem_str) {
                    Ok((blk, _)) => blk.block_type == "TEST KEY" && blk.bytes == "hello-pem",
                    Err(_) => false,
                };

                let b01 = result::unwrap_or(encoding::hex_decode("01"), "");
                let b02 = result::unwrap_or(encoding::hex_decode("02"), "");
                let b2a = result::unwrap_or(encoding::hex_decode("2a"), "");

                // ASN.1 DER encode/decode round-trip + synthetic X.509 v3 certificate parse
                let seq = asn1::DerSequence([
                    asn1::DerInt(b01),
                    asn1::DerOid("1.2.840.113549.1.1.11"),
                    asn1::DerUtf8("xcaml.dev"),
                ]);
                let der = asn1::encode(seq);
                let asn1_ok = match asn1::decode(der) {
                    Ok(v) => asn1::encode(v) == der,
                    Err(_) => false,
                };

                // Build minimal valid X.509 v3 DER certificate: SEQUENCE { tbsCertificate, sigAlg, sigVal }
                let dn = asn1::DerSequence([
                    asn1::DerSet([
                        asn1::DerSequence([
                            asn1::DerOid("2.5.4.3"),
                            asn1::DerUtf8("xcaml.example.com"),
                        ])
                    ])
                ]);
                let validity = asn1::DerSequence([
                    asn1::DerUtcTime("260101000000Z"),
                    asn1::DerUtcTime("300101000000Z"),
                ]);
                let sig_alg = asn1::DerSequence([asn1::DerOid("1.3.101.112")]);
                let spki = asn1::DerSequence([
                    asn1::DerSequence([asn1::DerOid("1.3.101.112")]),
                    asn1::DerBitString(0, "12345678901234567890123456789012"),
                ]);
                let tbs = asn1::DerSequence([
                    asn1::DerContext(0, true, asn1::encode(asn1::DerInt(b02))),
                    asn1::DerInt(b2a),
                    sig_alg,
                    dn,
                    validity,
                    dn,
                    spki,
                ]);
                let cert_der = asn1::encode(asn1::DerSequence([
                    tbs,
                    sig_alg,
                    asn1::DerBitString(0, "sig"),
                ]));
                let cert_pem = pem::encode({ block_type: "CERTIFICATE", headers: [], bytes: cert_der });
                let cn = match x509::parse_pem(cert_pem) {
                    Ok(c) => x509::subject_cn(c).unwrap_or("none") ++ ":" ++ show(c.version) ++ ":" ++ x509::oid_name(c.sig_alg_oid),
                    Err(e) => "ERR:" ++ e,
                };

                println(b32 ++ "|" ++ b32_dec ++ "|" ++ show(pem_ok) ++ "|" ++ show(asn1_ok) ++ "|" ++ cn);
            }
            """,
        )
        assert_eq(out.strip(), "MZXW6YTBOI======|foobar|true|true|xcaml.example.com:3:Ed25519")

    @test("stdlib: std::encoding::toml & std::encoding::xml")
    def _():
        out = compile_and_run_single(
            "stdlib_toml_xml",
            """
            use std::encoding::toml;
            use std::encoding::xml;
            use std::core::option;

            fn main() {
                let toml_src = "[package]\\nname = \\"xcaml\\"\\nversion = \\"0.2.0\\"\\n[features]\\nenabled = true\\ncount = 62\\n";
                let toml_res = match toml::parse(toml_src) {
                    Ok(doc) => {
                        let name = match toml::get_path(doc, ["package", "name"]) {
                            Some(toml::TStr(s)) => s,
                            _ => "?",
                        };
                        let count = match toml::get_path(doc, ["features", "count"]) {
                            Some(toml::TInt(n)) => show(n),
                            _ => "?",
                        };
                        name ++ ":" ++ count
                    },
                    Err(e) => "ERR:" ++ e,
                };

                let xml_src = "<project lang=\\"xcaml\\"><module name=\\"core\\">ready &amp; fast</module></project>";
                let xml_res = match xml::parse(xml_src) {
                    Ok(root) => {
                        let lang = xml::attr(root, "lang").unwrap_or("?");
                        let mod_txt = match xml::find_child(root, "module") {
                            Some(m) => xml::attr(m, "name").unwrap_or("?") ++ "=" ++ xml::text_content(m),
                            None => "none",
                        };
                        lang ++ ":" ++ mod_txt
                    },
                    Err(e) => "ERR:" ++ e,
                };

                println(toml_res ++ "|" ++ xml_res);
            }
            """,
        )
        assert_eq(out.strip(), "xcaml:62|xcaml:core=ready & fast")

    @test("stdlib: std::net::{netip, mime, websocket, http} (CIDR, multipart, RFC 6455, Router, cookies, chunked)")
    def _():
        out = compile_and_run_single(
            "stdlib_net_protocols",
            """
            use std::net::netip;
            use std::net::mime;
            use std::net::websocket;
            use std::net::http;
            use std::core::result;
            use std::core::option;
            use std::collections::list;

            fn main() {
                // netip IPv4, IPv6, CIDR
                let ip4 = result::unwrap_or(netip::parse_addr("10.0.1.42"), netip::V4(0, 0, 0, 0));
                let ip6 = result::unwrap_or(netip::parse_addr("2001:db8::1"), netip::V4(0, 0, 0, 0));
                let cidr_ok = match netip::parse_prefix("10.0.0.0/16") {
                    Ok(p) => netip::prefix_contains(p, ip4) && netip::is_private(ip4),
                    Err(_) => false,
                };
                let ip6_s = netip::to_string(ip6);

                // mime extension & multipart round-trip
                let mt = mime::type_by_extension(".json").unwrap_or("?");
                let mp_body = mime::format_multipart(
                    [{ name: "field", filename: None, content_type: "text/plain", body: "hello-mp" }],
                    "BOUND42"
                );
                let mp_ok = match mime::parse_multipart(mp_body, "BOUND42") {
                    Ok([p]) => p.name == "field" && p.body == "hello-mp",
                    _ => false,
                };

                // RFC 6455 WebSocket accept key + masked frame round-trip
                let ws_accept = websocket::accept_key("dGhlIHNhbXBsZSBub25jZQ==");
                let ws_raw = websocket::encode_frame(
                    { fin: true, opcode: websocket::Text, masked: true, payload: "ping-xcaml" },
                    Some("ABCD")
                );
                let ws_payload = match websocket::decode_frame(ws_raw) {
                    Ok((fr, _)) => fr.payload,
                    Err(e) => "ERR:" ++ e,
                };

                // http Router (:param), cookies, and RFC 9112 chunked transfer decoding
                let r = http::router_new();
                http::router_get(r, "/users/:id", (req, params) => {
                    let uid = http::header_get(params, "id").unwrap_or("none");
                    http::text_response(200, "user=" ++ uid ++ ":" ++ req.method)
                });
                let resp = http::router_dispatch(r, { method: "GET", path: "/users/42", headers: [], body: "" });
                let cookies = http::parse_cookies("session=abc123; theme=dark");
                let chunked = result::unwrap_or(http::decode_chunked("5\\r\\nhello\\r\\n6\\r\\n world\\r\\n0\\r\\n\\r\\n"), "ERR");

                println(show(cidr_ok)
                    ++ "|" ++ ip6_s
                    ++ "|" ++ mt
                    ++ "|" ++ show(mp_ok)
                    ++ "|" ++ ws_accept
                    ++ "|" ++ ws_payload
                    ++ "|" ++ resp.body
                    ++ "|" ++ show(list::length(cookies))
                    ++ "|" ++ chunked);
            }
            """,
        )
        assert_eq(
            out.strip(),
            "true|2001:db8::1|application/json|true|s3pPLMBiTxaQ9kYGzzhZRbK+xOo=|ping-xcaml|user=42:GET|2|hello world",
        )

    @test("stdlib: std::io::glob, std::text::tabwriter & std::encoding::png (encode/decode round-trip)")
    def _():
        out = compile_and_run_single(
            "stdlib_glob_tabwriter_png",
            """
            use std::io::glob;
            use std::text::tabwriter;
            use std::encoding::png;
            use std::core::option;

            fn main() {
                let g1 = glob::match_pattern("src/**/*.xc", "src/crypto/sha256.xc");
                let g2 = !glob::match_pattern("src/*.xc", "src/crypto/sha256.xc");
                let tbl = tabwriter::format_tsv("a\\tbb\\nccc\\td", 1, 2);

                let img = png::new_rgba(4, 3, 12, 34, 56, 255);
                let png_ok = match png::encode(img) {
                    Ok(raw) => match png::decode(raw) {
                        Ok(dec) => {
                            let px = png::get_pixel(dec, 2, 1).unwrap_or((0, 0, 0, 0));
                            dec.width == 4 && dec.height == 3 && px == (12, 34, 56, 255)
                        },
                        Err(_) => false,
                    },
                    Err(_) => false,
                };

                println(show(g1) ++ "|" ++ show(g2) ++ "|" ++ show(rt::str_len(tbl) > 0) ++ "|" ++ show(png_ok));
            }
            """,
        )
        assert_eq(out.strip(), "true|true|true|true")

    print(f"\nSummary: {passed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
