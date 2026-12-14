/// Standard library `std::json` — Go `encoding/json`-style recursive-descent
/// JSON parser & serializer written in pure XCaml.
use std::list;
use std::string;

pub type Json =
    | JNull
    | JBool(Bool)
    | JNumber(Float)
    | JString(String)
    | JArray(List<Json>)
    | JObject(List<(String, Json)>);

fn escape_json_string(s: String) -> String {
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

pub fn stringify(val: Json) -> String {
    match val {
        JNull => "null",
        JBool(true) => "true",
        JBool(false) => "false",
        JNumber(f) => rt::format_float(f),
        JString(s) => escape_json_string(s),
        JArray(xs) => "[" ++ string::join(",", list::map(xs, stringify)) ++ "]",
        JObject(kvs) => {
            let pairs = list::map(kvs, (kv) => {
                let (k, v) = kv;
                escape_json_string(k) ++ ":" ++ stringify(v)
            });
            "{" ++ string::join(",", pairs) ++ "}"
        },
    }
}

pub fn get(obj: Json, key: String) -> Option<Json> {
    match obj {
        JObject(kvs) =>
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

pub fn as_string(val: Json) -> Option<String> {
    match val {
        JString(s) => Some(s),
        _ => None,
    }
}

pub fn as_number(val: Json) -> Option<Float> {
    match val {
        JNumber(n) => Some(n),
        _ => None,
    }
}

pub fn as_bool(val: Json) -> Option<Bool> {
    match val {
        JBool(b) => Some(b),
        _ => None,
    }
}

pub fn as_array(val: Json) -> Option<List<Json>> {
    match val {
        JArray(xs) => Some(xs),
        _ => None,
    }
}

// =========================================================================
// Recursive-descent JSON parser
// =========================================================================

fn is_ws(c: Char) -> Bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

fn skip_ws(src: String, pos: Int) -> Int {
    let n = string::length(src);
    let mut i = pos;
    while i < n && is_ws(rt::str_get(src, i)) {
        i = i + 1;
    }
    i
}

fn parse_string_at(src: String, start: Int) -> Result<(String, Int), String> {
    let n = string::length(src);
    let buf = rt::buf_new(32);
    let mut i = start + 1;
    let mut done = false;
    let mut err = "";
    while i < n && !done && err == "" {
        let c = rt::str_get(src, i);
        if c == '"' {
            done = true;
            i = i + 1;
        } else if c == '\\' {
            if i + 1 >= n {
                err = "unterminated escape in JSON string";
            } else {
                let esc = rt::str_get(src, i + 1);
                match esc {
                    '"' => rt::buf_push_char(buf, '"'),
                    '\\' => rt::buf_push_char(buf, '\\'),
                    '/' => rt::buf_push_char(buf, '/'),
                    'n' => rt::buf_push_char(buf, '\n'),
                    'r' => rt::buf_push_char(buf, '\r'),
                    't' => rt::buf_push_char(buf, '\t'),
                    _ => { err = "unsupported JSON escape sequence"; },
                }
                i = i + 2;
            }
        } else {
            rt::buf_push_char(buf, c);
            i = i + 1;
        }
    }
    if err != "" {
        Err(err)
    } else if !done {
        Err("unterminated JSON string")
    } else {
        Ok((rt::buf_contents(buf), i))
    }
}

fn is_num_char(c: Char) -> Bool {
    let code = rt::char_code(c);
    (code >= 48 && code <= 57) || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E'
}

fn parse_number_at(src: String, start: Int) -> Result<(Json, Int), String> {
    let n = string::length(src);
    let mut i = start;
    while i < n && is_num_char(rt::str_get(src, i)) {
        i = i + 1;
    }
    let slice = rt::str_sub(src, start, i - start);
    match rt::parse_float(slice) {
        Some(f) => Ok((JNumber(f), i)),
        None => Err("invalid JSON number: " ++ slice),
    }
}

fn parse_value(src: String, pos: Int) -> Result<(Json, Int), String> {
    let i = skip_ws(src, pos);
    let n = string::length(src);
    if i >= n {
        Err("unexpected end of JSON input")
    } else {
        let c = rt::str_get(src, i);
        if c == '"' {
            match parse_string_at(src, i) {
                Ok((s, next)) => Ok((JString(s), next)),
                Err(e) => Err(e),
            }
        } else if c == '[' {
            parse_array(src, i + 1, [])
        } else if c == '{' {
            parse_object(src, i + 1, [])
        } else if c == 't' && i + 4 <= n && rt::str_sub(src, i, 4) == "true" {
            Ok((JBool(true), i + 4))
        } else if c == 'f' && i + 5 <= n && rt::str_sub(src, i, 5) == "false" {
            Ok((JBool(false), i + 5))
        } else if c == 'n' && i + 4 <= n && rt::str_sub(src, i, 4) == "null" {
            Ok((JNull, i + 4))
        } else if is_num_char(c) {
            parse_number_at(src, i)
        } else {
            Err("unexpected character in JSON at offset " ++ int_to_string(i))
        }
    }
}

fn parse_array(src: String, pos: Int, acc: List<Json>) -> Result<(Json, Int), String> {
    let i = skip_ws(src, pos);
    let n = string::length(src);
    if i >= n {
        Err("unterminated JSON array")
    } else if rt::str_get(src, i) == ']' {
        Ok((JArray(list::rev(acc)), i + 1))
    } else {
        match parse_value(src, i) {
            Err(e) => Err(e),
            Ok((v, after_v)) => {
                let j = skip_ws(src, after_v);
                if j >= n {
                    Err("unterminated JSON array")
                } else if rt::str_get(src, j) == ',' {
                    parse_array(src, j + 1, list::cons(v, acc))
                } else if rt::str_get(src, j) == ']' {
                    Ok((JArray(list::rev(list::cons(v, acc))), j + 1))
                } else {
                    Err("expected ',' or ']' in JSON array")
                }
            },
        }
    }
}

fn parse_object(src: String, pos: Int, acc: List<(String, Json)>) -> Result<(Json, Int), String> {
    let i = skip_ws(src, pos);
    let n = string::length(src);
    if i >= n {
        Err("unterminated JSON object")
    } else if rt::str_get(src, i) == '}' {
        Ok((JObject(list::rev(acc)), i + 1))
    } else if rt::str_get(src, i) != '"' {
        Err("expected string key in JSON object")
    } else {
        match parse_string_at(src, i) {
            Err(e) => Err(e),
            Ok((key, after_k)) => {
                let cpos = skip_ws(src, after_k);
                if cpos >= n || rt::str_get(src, cpos) != ':' {
                    Err("expected ':' after JSON object key")
                } else {
                    match parse_value(src, cpos + 1) {
                        Err(e) => Err(e),
                        Ok((v, after_v)) => {
                            let j = skip_ws(src, after_v);
                            if j >= n {
                                Err("unterminated JSON object")
                            } else if rt::str_get(src, j) == ',' {
                                parse_object(src, j + 1, list::cons((key, v), acc))
                            } else if rt::str_get(src, j) == '}' {
                                Ok((JObject(list::rev(list::cons((key, v), acc))), j + 1))
                            } else {
                                Err("expected ',' or '}' in JSON object")
                            }
                        },
                    }
                }
            },
        }
    }
}

pub fn parse(input: String) -> Result<Json, String> {
    match parse_value(input, 0) {
        Err(e) => Err(e),
        Ok((v, next)) => {
            let rest = skip_ws(input, next);
            if rest == string::length(input) {
                Ok(v)
            } else {
                Err("trailing characters after JSON value")
            }
        },
    }
}
