/// Standard library `std::path` — Go `path/filepath`-style path manipulation in pure XCaml.
use std::list;
use std::string;

pub fn is_absolute(p: String) -> Bool {
    string::starts_with(p, "/")
}

fn trim_trailing_slashes(p: String) -> String {
    let n = string::length(p);
    if n <= 1 {
        p
    } else if string::ends_with(p, "/") {
        match string::slice(p, 0, n - 1) {
            Some(sub) => trim_trailing_slashes(sub),
            None => p,
        }
    } else {
        p
    }
}

pub fn join(a: String, b: String) -> String {
    if string::is_empty(a) {
        b
    } else if string::is_empty(b) {
        a
    } else if is_absolute(b) {
        b
    } else if string::ends_with(a, "/") {
        a ++ b
    } else {
        a ++ "/" ++ b
    }
}

fn last_slash_index(p: String, i: Int) -> Option<Int> {
    if i < 0 {
        None
    } else if rt::str_get(p, i) == '/' {
        Some(i)
    } else {
        last_slash_index(p, i - 1)
    }
}

pub fn basename(p: String) -> String {
    let clean = trim_trailing_slashes(p);
    if clean == "/" || clean == "" {
        clean
    } else {
        let n = string::length(clean);
        match last_slash_index(clean, n - 1) {
            None => clean,
            Some(idx) =>
                match string::slice(clean, idx + 1, n - idx - 1) {
                    Some(s) => s,
                    None => clean,
                },
        }
    }
}

pub fn dirname(p: String) -> String {
    let clean = trim_trailing_slashes(p);
    if clean == "/" {
        "/"
    } else {
        let n = string::length(clean);
        match last_slash_index(clean, n - 1) {
            None => ".",
            Some(0) => "/",
            Some(idx) =>
                match string::slice(clean, 0, idx) {
                    Some(s) => s,
                    None => ".",
                },
        }
    }
}

fn last_dot_index(name: String, i: Int) -> Option<Int> {
    if i <= 0 {
        None
    } else if rt::str_get(name, i) == '.' {
        Some(i)
    } else {
        last_dot_index(name, i - 1)
    }
}

pub fn extension(p: String) -> Option<String> {
    let base = basename(p);
    let n = string::length(base);
    match last_dot_index(base, n - 1) {
        None => None,
        Some(idx) => string::slice(base, idx + 1, n - idx - 1),
    }
}

pub fn normalize(p: String) -> String {
    let abs = is_absolute(p);
    let parts = string::split(p, '/');
    let stack = list::fold(parts, [], (acc, seg) => {
        if seg == "" || seg == "." {
            acc
        } else if seg == ".." {
            match acc {
                [] => if abs { [] } else { list::cons("..", acc) },
                ["..", .._] => list::cons("..", acc),
                [_, ..tl] => tl,
            }
        } else {
            list::cons(seg, acc)
        }
    });
    let joined = string::join("/", list::rev(stack));
    if abs {
        "/" ++ joined
    } else if joined == "" {
        "."
    } else {
        joined
    }
}
