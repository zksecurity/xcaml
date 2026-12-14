// std::fmt — Formatted I/O and string formatting in pure XCaml (Go `fmt`)

use std::list;

pub type Arg =
    | Str(String)
    | IntVal(Int)
    | FloatVal(Float)
    | BoolVal(Bool);

/// Escape and double-quote a string (Go `%q` / `strconv.Quote`).
pub fn quote(s: String) -> String {
    let n = rt::str_len(s);
    let buf = rt::buf_new(n + 4);
    rt::buf_push_char(buf, '"');
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        if c == '"' { rt::buf_push_str(buf, "\\\""); }
        else if c == '\\' { rt::buf_push_str(buf, "\\\\"); }
        else if c == '\n' { rt::buf_push_str(buf, "\\n"); }
        else if c == '\r' { rt::buf_push_str(buf, "\\r"); }
        else if c == '\t' { rt::buf_push_str(buf, "\\t"); }
        else { rt::buf_push_char(buf, c); }
        i = i + 1;
    }
    rt::buf_push_char(buf, '"');
    rt::buf_contents(buf)
}

fn format_arg(spec: Char, arg: Arg) -> String {
    match (spec, arg) {
        ('q', Str(s)) => quote(s),
        ('x', IntVal(n)) => rt::int_to_hex(n),
        ('X', IntVal(n)) => rt::int_to_hex_upper(n),
        (_, Str(s)) => s,
        (_, IntVal(n)) => int_to_string(n),
        (_, FloatVal(f)) => rt::format_float(f),
        (_, BoolVal(b)) => bool_to_string(b),
    }
}

/// Format a template string with typed arguments (Go `fmt.Sprintf`).
/// Supports verbs: `%s`, `%d`, `%f`, `%b`, `%v`, `%x`, `%X`, `%q`, and `%%`.
pub fn sprintf(template: String, args: List<Arg>) -> String {
    let n = rt::str_len(template);
    let buf = rt::buf_new(n + 32);
    let mut i = 0;
    let mut arg_idx = 0;
    while i < n {
        let c = rt::str_get(template, i);
        if c == '%' && i + 1 < n {
            let next_c = rt::str_get(template, i + 1);
            if next_c == '%' {
                rt::buf_push_char(buf, '%');
                i = i + 2;
            } else {
                match list::nth(args, arg_idx) {
                    Some(a) => {
                        rt::buf_push_str(buf, format_arg(next_c, a));
                        arg_idx = arg_idx + 1;
                    },
                    None => {
                        rt::buf_push_str(buf, "%!(MISSING)");
                    },
                }
                i = i + 2;
            }
        } else {
            rt::buf_push_char(buf, c);
            i = i + 1;
        }
    }
    rt::buf_contents(buf)
}

/// Print formatted string to stdout without trailing newline (Go `fmt.Printf`).
pub fn printf(template: String, args: List<Arg>) -> Unit {
    rt::io_print(sprintf(template, args))
}

/// Print formatted string to stdout with trailing newline.
pub fn println_fmt(template: String, args: List<Arg>) -> Unit {
    rt::io_println(sprintf(template, args))
}
