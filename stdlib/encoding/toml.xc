/// Standard library `std::encoding::toml` — Rust `toml`-inspired TOML parser,
/// accessor, and serializer in pure XCaml.
use std::list;
use std::string;

pub type TomlValue =
    | TStr(String)
    | TInt(Int)
    | TFloat(Float)
    | TBool(Bool)
    | TArray(List<TomlValue>)
    | TTable(List<(String, TomlValue)>);

// =========================================================================
// Accessors
// =========================================================================

/// Looks up a direct key inside a `TTable`.
pub fn get(table: TomlValue, key: String) -> Option<TomlValue> {
    match table {
        TTable(kvs) =>
            match list::find(kvs, (kv) => {
                let (k, _) = kv;
                k == key
            }) {
                Some((_, v)) => Some(v),
                None => None,
            },
        _ => None,
    }
}

/// Looks up a nested key path inside nested `TTable`s.
pub fn get_path(table: TomlValue, path: List<String>) -> Option<TomlValue> {
    match path {
        [] => Some(table),
        [k, ..rest] =>
            match get(table, k) {
                Some(next) => get_path(next, rest),
                None => None,
            },
    }
}

// =========================================================================
// Table insertion helpers
// =========================================================================

fn replace_or_append(
    kvs: List<(String, TomlValue)>,
    key: String,
    val: TomlValue,
) -> List<(String, TomlValue)> {
    let mut found = false;
    let updated = list::map(kvs, (kv) => {
        let (k, old_v) = kv;
        if k == key {
            found = true;
            (k, val)
        } else {
            (k, old_v)
        }
    });
    if found {
        updated
    } else {
        list::append(updated, [(key, val)])
    }
}

fn ensure_table_path(root: TomlValue, path: List<String>) -> Result<TomlValue, String> {
    match path {
        [] => Ok(root),
        [k, ..rest] =>
            match root {
                TTable(kvs) => {
                    let sub_res = match get(root, k) {
                        None => Ok(TTable([])),
                        Some(TTable(sub_kvs)) => Ok(TTable(sub_kvs)),
                        Some(_) => Err("key '" ++ k ++ "' is already defined as a non-table"),
                    };
                    match sub_res {
                        Err(e) => Err(e),
                        Ok(sub_tbl) =>
                            match ensure_table_path(sub_tbl, rest) {
                                Err(e) => Err(e),
                                Ok(new_sub) => Ok(TTable(replace_or_append(kvs, k, new_sub))),
                            },
                    }
                },
                _ => Err("cannot create subtable inside non-table value"),
            },
    }
}

fn set_path(root: TomlValue, path: List<String>, val: TomlValue) -> Result<TomlValue, String> {
    match path {
        [] => Err("empty TOML key path"),
        [k] =>
            match root {
                TTable(kvs) => Ok(TTable(replace_or_append(kvs, k, val))),
                _ => Err("cannot set key on non-table value"),
            },
        [k, ..rest] =>
            match root {
                TTable(kvs) => {
                    let sub_res = match get(root, k) {
                        None => Ok(TTable([])),
                        Some(TTable(sub_kvs)) => Ok(TTable(sub_kvs)),
                        Some(_) => Err("key '" ++ k ++ "' is already defined as a non-table"),
                    };
                    match sub_res {
                        Err(e) => Err(e),
                        Ok(sub_tbl) =>
                            match set_path(sub_tbl, rest, val) {
                                Err(e) => Err(e),
                                Ok(new_sub) => Ok(TTable(replace_or_append(kvs, k, new_sub))),
                            },
                    }
                },
                _ => Err("cannot descend into non-table value"),
            },
    }
}

// =========================================================================
// Lexing & cursor helpers
// =========================================================================

fn is_inline_ws(c: Char) -> Bool {
    c == ' ' || c == '\t'
}

fn is_bare_key_char(c: Char) -> Bool {
    let code = rt::char_code(c);
    (code >= 65 && code <= 90)
        || (code >= 97 && code <= 122)
        || (code >= 48 && code <= 57)
        || c == '_'
        || c == '-'
}

fn skip_inline_ws(src: String, pos: Int) -> Int {
    let n = string::length(src);
    let mut i = pos;
    while i < n && is_inline_ws(rt::str_get(src, i)) {
        i = i + 1;
    }
    i
}

fn skip_ws_and_comments(src: String, pos: Int) -> Int {
    let n = string::length(src);
    let mut i = pos;
    let mut go = true;
    while i < n && go {
        let c = rt::str_get(src, i);
        if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
            i = i + 1;
        } else if c == '#' {
            while i < n && rt::str_get(src, i) != '\n' {
                i = i + 1;
            }
        } else {
            go = false;
        }
    }
    i
}

fn skip_to_eol(src: String, pos: Int) -> Result<Int, String> {
    let n = string::length(src);
    let i = skip_inline_ws(src, pos);
    if i >= n {
        Ok(i)
    } else {
        let c = rt::str_get(src, i);
        if c == '\n' {
            Ok(i + 1)
        } else if c == '\r' {
            if i + 1 < n && rt::str_get(src, i + 1) == '\n' {
                Ok(i + 2)
            } else {
                Ok(i + 1)
            }
        } else if c == '#' {
            let mut j = i;
            while j < n && rt::str_get(src, j) != '\n' {
                j = j + 1;
            }
            if j < n { Ok(j + 1) } else { Ok(j) }
        } else {
            Err("unexpected trailing token in TOML at offset " ++ int_to_string(i))
        }
    }
}

fn parse_basic_string(src: String, start: Int) -> Result<(String, Int), String> {
    let n = string::length(src);
    let buf = rt::buf_new(32);
    let mut i = start + 1;
    let mut done = false;
    let mut err_msg = "";
    while i < n && !done && err_msg == "" {
        let c = rt::str_get(src, i);
        if c == '"' {
            done = true;
            i = i + 1;
        } else if c == '\n' || c == '\r' {
            err_msg = "unterminated TOML basic string";
        } else if c == '\\' {
            if i + 1 >= n {
                err_msg = "unterminated escape in TOML string";
            } else {
                let esc = rt::str_get(src, i + 1);
                match esc {
                    '"' => rt::buf_push_char(buf, '"'),
                    '\\' => rt::buf_push_char(buf, '\\'),
                    'n' => rt::buf_push_char(buf, '\n'),
                    'r' => rt::buf_push_char(buf, '\r'),
                    't' => rt::buf_push_char(buf, '\t'),
                    'b' => rt::buf_push_byte(buf, 8),
                    'f' => rt::buf_push_byte(buf, 12),
                    _ => { err_msg = "unsupported TOML escape sequence"; },
                }
                i = i + 2;
            }
        } else {
            rt::buf_push_char(buf, c);
            i = i + 1;
        }
    }
    if err_msg != "" {
        Err(err_msg)
    } else if !done {
        Err("unterminated TOML basic string")
    } else {
        Ok((rt::buf_contents(buf), i))
    }
}

fn parse_literal_string(src: String, start: Int) -> Result<(String, Int), String> {
    let n = string::length(src);
    let buf = rt::buf_new(32);
    let mut i = start + 1;
    let mut done = false;
    let mut err_msg = "";
    while i < n && !done && err_msg == "" {
        let c = rt::str_get(src, i);
        if c == '\'' {
            done = true;
            i = i + 1;
        } else if c == '\n' || c == '\r' {
            err_msg = "unterminated TOML literal string";
        } else {
            rt::buf_push_char(buf, c);
            i = i + 1;
        }
    }
    if err_msg != "" {
        Err(err_msg)
    } else if !done {
        Err("unterminated TOML literal string")
    } else {
        Ok((rt::buf_contents(buf), i))
    }
}

fn parse_single_key(src: String, pos: Int) -> Result<(String, Int), String> {
    let n = string::length(src);
    let i = skip_inline_ws(src, pos);
    if i >= n {
        Err("expected TOML key")
    } else {
        let c = rt::str_get(src, i);
        if c == '"' {
            parse_basic_string(src, i)
        } else if c == '\'' {
            parse_literal_string(src, i)
        } else {
            let mut j = i;
            while j < n && is_bare_key_char(rt::str_get(src, j)) {
                j = j + 1;
            }
            if j == i {
                Err("invalid TOML key at offset " ++ int_to_string(i))
            } else {
                Ok((rt::str_sub(src, i, j - i), j))
            }
        }
    }
}

fn parse_dotted_key(src: String, pos: Int, acc: List<String>) -> Result<(List<String>, Int), String> {
    match parse_single_key(src, pos) {
        Err(e) => Err(e),
        Ok((k, after_k)) => {
            let i = skip_inline_ws(src, after_k);
            let n = string::length(src);
            if i < n && rt::str_get(src, i) == '.' {
                parse_dotted_key(src, i + 1, list::cons(k, acc))
            } else {
                Ok((list::rev(list::cons(k, acc)), i))
            }
        },
    }
}

fn strip_underscores(s: String) -> String {
    let n = string::length(s);
    let buf = rt::buf_new(n);
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        if c != '_' {
            rt::buf_push_char(buf, c);
        }
        i = i + 1;
    }
    rt::buf_contents(buf)
}

fn is_value_delim(c: Char) -> Bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == ',' || c == ']' || c == '}' || c == '#'
}

fn parse_number_or_bool(src: String, start: Int) -> Result<(TomlValue, Int), String> {
    let n = string::length(src);
    let mut i = start;
    while i < n && !is_value_delim(rt::str_get(src, i)) {
        i = i + 1;
    }
    let tok = rt::str_sub(src, start, i - start);
    if tok == "true" {
        Ok((TBool(true), i))
    } else if tok == "false" {
        Ok((TBool(false), i))
    } else {
        let clean = strip_underscores(tok);
        let is_hex = string::starts_with(clean, "0x") || string::starts_with(clean, "0X");
        let is_float_tok = !is_hex
            && (string::contains(clean, ".")
                || string::contains(clean, "e")
                || string::contains(clean, "E"));
        if is_float_tok {
            match rt::parse_float(clean) {
                Some(f) => Ok((TFloat(f), i)),
                None => Err("invalid TOML float: " ++ tok),
            }
        } else {
            match rt::parse_int(clean) {
                Some(v) => Ok((TInt(v), i)),
                None => Err("invalid TOML value: " ++ tok),
            }
        }
    }
}

fn parse_value(src: String, pos: Int) -> Result<(TomlValue, Int), String> {
    let n = string::length(src);
    let i = skip_inline_ws(src, pos);
    if i >= n {
        Err("unexpected EOF expecting TOML value")
    } else {
        let c = rt::str_get(src, i);
        if c == '"' {
            match parse_basic_string(src, i) {
                Err(e) => Err(e),
                Ok((s, next)) => Ok((TStr(s), next)),
            }
        } else if c == '\'' {
            match parse_literal_string(src, i) {
                Err(e) => Err(e),
                Ok((s, next)) => Ok((TStr(s), next)),
            }
        } else if c == '[' {
            parse_array(src, i + 1, [])
        } else if c == '{' {
            parse_inline_table(src, i + 1, TTable([]))
        } else {
            parse_number_or_bool(src, i)
        }
    }
}

fn parse_array(src: String, pos: Int, acc: List<TomlValue>) -> Result<(TomlValue, Int), String> {
    let n = string::length(src);
    let i = skip_ws_and_comments(src, pos);
    if i >= n {
        Err("unterminated TOML array")
    } else if rt::str_get(src, i) == ']' {
        Ok((TArray(list::rev(acc)), i + 1))
    } else {
        match parse_value(src, i) {
            Err(e) => Err(e),
            Ok((v, after_v)) => {
                let j = skip_ws_and_comments(src, after_v);
                if j >= n {
                    Err("unterminated TOML array")
                } else if rt::str_get(src, j) == ',' {
                    parse_array(src, j + 1, list::cons(v, acc))
                } else if rt::str_get(src, j) == ']' {
                    Ok((TArray(list::rev(list::cons(v, acc))), j + 1))
                } else {
                    Err("expected ',' or ']' in TOML array at offset " ++ int_to_string(j))
                }
            },
        }
    }
}

fn parse_inline_table(src: String, pos: Int, tbl: TomlValue) -> Result<(TomlValue, Int), String> {
    let n = string::length(src);
    let i = skip_inline_ws(src, pos);
    if i >= n {
        Err("unterminated TOML inline table")
    } else if rt::str_get(src, i) == '}' {
        Ok((tbl, i + 1))
    } else {
        match parse_dotted_key(src, i, []) {
            Err(e) => Err(e),
            Ok((kpath, after_k)) => {
                let eq_pos = skip_inline_ws(src, after_k);
                if eq_pos >= n || rt::str_get(src, eq_pos) != '=' {
                    Err("expected '=' in TOML inline table")
                } else {
                    match parse_value(src, eq_pos + 1) {
                        Err(e) => Err(e),
                        Ok((v, after_v)) =>
                            match set_path(tbl, kpath, v) {
                                Err(e) => Err(e),
                                Ok(new_tbl) => {
                                    let j = skip_inline_ws(src, after_v);
                                    if j >= n {
                                        Err("unterminated TOML inline table")
                                    } else if rt::str_get(src, j) == ',' {
                                        parse_inline_table(src, j + 1, new_tbl)
                                    } else if rt::str_get(src, j) == '}' {
                                        Ok((new_tbl, j + 1))
                                    } else {
                                        Err("expected ',' or '}' in TOML inline table")
                                    }
                                },
                            },
                    }
                }
            },
        }
    }
}

fn parse_document(
    src: String,
    pos: Int,
    root: TomlValue,
    section: List<String>,
) -> Result<TomlValue, String> {
    let n = string::length(src);
    let i = skip_ws_and_comments(src, pos);
    if i >= n {
        Ok(root)
    } else if rt::str_get(src, i) == '[' {
        match parse_dotted_key(src, i + 1, []) {
            Err(e) => Err(e),
            Ok((sec_path, after_k)) => {
                let close_pos = skip_inline_ws(src, after_k);
                if close_pos >= n || rt::str_get(src, close_pos) != ']' {
                    Err("expected ']' closing TOML table header")
                } else {
                    match skip_to_eol(src, close_pos + 1) {
                        Err(e) => Err(e),
                        Ok(next_line) =>
                            match ensure_table_path(root, sec_path) {
                                Err(e) => Err(e),
                                Ok(new_root) => parse_document(src, next_line, new_root, sec_path),
                            },
                    }
                }
            },
        }
    } else {
        match parse_dotted_key(src, i, []) {
            Err(e) => Err(e),
            Ok((key_path, after_k)) => {
                let eq_pos = skip_inline_ws(src, after_k);
                if eq_pos >= n || rt::str_get(src, eq_pos) != '=' {
                    Err("expected '=' after TOML key at offset " ++ int_to_string(eq_pos))
                } else {
                    match parse_value(src, eq_pos + 1) {
                        Err(e) => Err(e),
                        Ok((val, after_v)) =>
                            match skip_to_eol(src, after_v) {
                                Err(e) => Err(e),
                                Ok(next_line) => {
                                    let full_path = list::append(section, key_path);
                                    match set_path(root, full_path, val) {
                                        Err(e) => Err(e),
                                        Ok(new_root) => parse_document(src, next_line, new_root, section),
                                    }
                                },
                            },
                    }
                }
            },
        }
    }
}

/// Parses a TOML document into a root `TTable`.
pub fn parse(input: String) -> Result<TomlValue, String> {
    parse_document(input, 0, TTable([]), [])
}

// =========================================================================
// Serializer
// =========================================================================

fn escape_basic_string(s: String) -> String {
    let n = string::length(s);
    let buf = rt::buf_new(n + 4);
    rt::buf_push_char(buf, '"');
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        match c {
            '"' => rt::buf_push_str(buf, "\\\""),
            '\\' => rt::buf_push_str(buf, "\\\\"),
            '\n' => rt::buf_push_str(buf, "\\n"),
            '\r' => rt::buf_push_str(buf, "\\r"),
            '\t' => rt::buf_push_str(buf, "\\t"),
            _ => rt::buf_push_char(buf, c),
        }
        i = i + 1;
    }
    rt::buf_push_char(buf, '"');
    rt::buf_contents(buf)
}

fn is_bare_key(s: String) -> Bool {
    let n = string::length(s);
    if n == 0 {
        false
    } else {
        let mut i = 0;
        let mut ok = true;
        while i < n && ok {
            if !is_bare_key_char(rt::str_get(s, i)) {
                ok = false;
            }
            i = i + 1;
        }
        ok
    }
}

fn format_key(k: String) -> String {
    if is_bare_key(k) { k } else { escape_basic_string(k) }
}

fn format_toml_float(f: Float) -> String {
    let s = rt::format_float(f);
    if string::contains(s, ".") || string::contains(s, "e") || string::contains(s, "E") {
        s
    } else {
        s ++ ".0"
    }
}

fn stringify_inline(val: TomlValue) -> String {
    match val {
        TStr(s) => escape_basic_string(s),
        TInt(n) => int_to_string(n),
        TFloat(f) => format_toml_float(f),
        TBool(true) => "true",
        TBool(false) => "false",
        TArray(xs) => "[" ++ string::join(", ", list::map(xs, stringify_inline)) ++ "]",
        TTable(kvs) => {
            let pairs = list::map(kvs, (kv) => {
                let (k, v) = kv;
                format_key(k) ++ " = " ++ stringify_inline(v)
            });
            "{ " ++ string::join(", ", pairs) ++ " }"
        },
    }
}

fn is_table(val: TomlValue) -> Bool {
    match val {
        TTable(_) => true,
        _ => false,
    }
}

fn emit_table(buf: rt::Buffer, prefix: List<String>, kvs: List<(String, TomlValue)>) -> Unit {
    let scalars = list::filter(kvs, (kv) => {
        let (_, v) = kv;
        !is_table(v)
    });
    let subtables = list::filter(kvs, (kv) => {
        let (_, v) = kv;
        is_table(v)
    });

    if !list::is_empty(prefix) && (!list::is_empty(scalars) || list::is_empty(subtables)) {
        let hdr = string::join(".", list::map(prefix, format_key));
        rt::buf_push_str(buf, "[" ++ hdr ++ "]\n");
    }

    list::for_each(scalars, (kv) => {
        let (k, v) = kv;
        rt::buf_push_str(buf, format_key(k) ++ " = " ++ stringify_inline(v) ++ "\n");
    });

    list::for_each(subtables, (kv) => {
        let (k, v) = kv;
        match v {
            TTable(sub_kvs) => {
                let next_prefix = list::append(prefix, [k]);
                if !list::is_empty(scalars) || !list::is_empty(prefix) {
                    rt::buf_push_char(buf, '\n');
                }
                emit_table(buf, next_prefix, sub_kvs);
            },
            _ => (),
        }
    });
}

/// Serializes a `TomlValue` to TOML text.
pub fn stringify(val: TomlValue) -> String {
    match val {
        TTable(kvs) => {
            let buf = rt::buf_new(128);
            emit_table(buf, [], kvs);
            rt::buf_contents(buf)
        },
        _ => stringify_inline(val),
    }
}
