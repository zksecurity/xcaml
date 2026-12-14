// std::flag — Command-line flag parsing in pure XCaml (Go `flag`)

use std::collections;
use std::list;
use std::string;

pub type ParsedFlags = {
    values: collections::HashMap<String, String>,
    positional: List<String>,
};

fn strip_leading_dashes(s: String) -> String {
    if string::starts_with(s, "--") { rt::str_sub(s, 2, rt::str_len(s) - 2) }
    else if string::starts_with(s, "-") { rt::str_sub(s, 1, rt::str_len(s) - 1) }
    else { s }
}

/// Parse an argv slice into flags and positional arguments.
/// Supports `-flag`, `--flag`, `--flag=value`, `--flag value`, and `--` terminator.
/// `bool_flags` lists flag names that take no value argument (e.g. `["verbose", "v"]`).
pub fn parse(argv: List<String>, bool_flags: List<String>) -> ParsedFlags {
    let values = collections::new_map();
    let mut pos: List<String> = [];
    parse_loop(argv, bool_flags, values, pos, false)
}

fn parse_loop(
    argv: List<String>,
    bool_flags: List<String>,
    values: collections::HashMap<String, String>,
    pos: List<String>,
    only_pos: Bool
) -> ParsedFlags {
    match argv {
        [] => { values: values, positional: list::rev(pos) },
        [arg, ...rest] => {
            if only_pos {
                parse_loop(rest, bool_flags, values, rt::list_cons(arg, pos), true)
            } else if arg == "--" {
                parse_loop(rest, bool_flags, values, pos, true)
            } else if string::starts_with(arg, "-") && rt::str_len(arg) > 1 {
                let body = strip_leading_dashes(arg);
                match string::index_of(body, "=") {
                    Some(eq_idx) => {
                        let k = rt::str_sub(body, 0, eq_idx);
                        let v = rt::str_sub(body, eq_idx + 1, rt::str_len(body) - eq_idx - 1);
                        collections::insert(values, k, v);
                        parse_loop(rest, bool_flags, values, pos, false)
                    },
                    None => {
                        if list::contains(bool_flags, body) {
                            collections::insert(values, body, "true");
                            parse_loop(rest, bool_flags, values, pos, false)
                        } else {
                            match rest {
                                [next_val, ...tail] => {
                                    if string::starts_with(next_val, "-") && rt::str_len(next_val) > 1 {
                                        collections::insert(values, body, "true");
                                        parse_loop(rest, bool_flags, values, pos, false)
                                    } else {
                                        collections::insert(values, body, next_val);
                                        parse_loop(tail, bool_flags, values, pos, false)
                                    }
                                },
                                [] => {
                                    collections::insert(values, body, "true");
                                    parse_loop([], bool_flags, values, pos, false)
                                },
                            }
                        }
                    },
                }
            } else {
                parse_loop(rest, bool_flags, values, rt::list_cons(arg, pos), false)
            }
        },
    }
}

/// Get a string flag with default value (Go `flag.String`).
pub fn get_string(f: ParsedFlags, name: String, default: String) -> String {
    match collections::get(f.values, name) {
        Some(v) => v,
        None => default,
    }
}

/// Get an integer flag with default value (Go `flag.Int`).
pub fn get_int(f: ParsedFlags, name: String, default: Int) -> Int {
    match collections::get(f.values, name) {
        Some(v) => match string::to_int(v) {
            Some(n) => n,
            None => default,
        },
        None => default,
    }
}

/// Get a boolean flag with default value (Go `flag.Bool`).
pub fn get_bool(f: ParsedFlags, name: String, default: Bool) -> Bool {
    match collections::get(f.values, name) {
        Some(v) => {
            let low = string::to_lower(v);
            if low == "true" || low == "1" || low == "yes" { true }
            else if low == "false" || low == "0" || low == "no" { false }
            else { default }
        },
        None => default,
    }
}

/// Check whether a flag was explicitly provided.
pub fn has(f: ParsedFlags, name: String) -> Bool {
    collections::contains(f.values, name)
}

/// Return remaining non-flag positional arguments (Go `flag.Args`).
pub fn args(f: ParsedFlags) -> List<String> {
    f.positional
}
