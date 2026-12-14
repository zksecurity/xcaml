// std::url — RFC 3986 URL parsing, building & query codecs (Go `net/url`)

use std::list;
use std::string;

pub type Url = {
    scheme: String,
    host: String,
    port: Option<Int>,
    path: String,
    raw_query: String,
    fragment: String,
};

fn hex_nibble(n: Int) -> Char {
    let digits = "0123456789ABCDEF";
    rt::str_get(digits, rt::bit_and(n, 15))
}

fn hex_digit_val(c: Char) -> Option<Int> {
    let code = rt::char_code(c);
    if code >= 48 && code <= 57 { Some(code - 48) }
    else if code >= 65 && code <= 70 { Some(code - 55) }
    else if code >= 97 && code <= 102 { Some(code - 87) }
    else { None }
}

fn is_unreserved(c: Char) -> Bool {
    let code = rt::char_code(c);
    (code >= 65 && code <= 90)
        || (code >= 97 && code <= 122)
        || (code >= 48 && code <= 57)
        || c == '-' || c == '_' || c == '.' || c == '~'
}

/// Percent-encode a string for URL query parameters (Go `url.QueryEscape`).
pub fn query_escape(s: String) -> String {
    let n = rt::str_len(s);
    let buf = rt::buf_new(n + 16);
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        if c == ' ' {
            rt::buf_push_char(buf, '+');
        } else if is_unreserved(c) {
            rt::buf_push_char(buf, c);
        } else {
            let b = rt::str_byte_at(s, i);
            rt::buf_push_char(buf, '%');
            rt::buf_push_char(buf, hex_nibble(rt::bit_shr(b, 4)));
            rt::buf_push_char(buf, hex_nibble(rt::bit_and(b, 15)));
        }
        i = i + 1;
    }
    rt::buf_contents(buf)
}

/// Percent-decode a URL query component (Go `url.QueryUnescape`).
pub fn query_unescape(s: String) -> Result<String, String> {
    let n = rt::str_len(s);
    let buf = rt::buf_new(n);
    let mut i = 0;
    let mut err_msg = "";
    while i < n && rt::str_len(err_msg) == 0 {
        let c = rt::str_get(s, i);
        if c == '+' {
            rt::buf_push_char(buf, ' ');
            i = i + 1;
        } else if c == '%' {
            if i + 2 >= n {
                err_msg = "invalid percent-escape at end of string";
            } else {
                match (hex_digit_val(rt::str_get(s, i + 1)), hex_digit_val(rt::str_get(s, i + 2))) {
                    (Some(hi), Some(lo)) => {
                        rt::buf_push_byte(buf, rt::bit_or(rt::bit_shl(hi, 4), lo));
                        i = i + 3;
                    },
                    _ => {
                        err_msg = "invalid hex digits in percent-escape";
                    },
                }
            }
        } else {
            rt::buf_push_char(buf, c);
            i = i + 1;
        }
    }
    if rt::str_len(err_msg) > 0 { Err(err_msg) }
    else { Ok(rt::buf_contents(buf)) }
}

/// Parse a URL query string `k1=v1&k2=v2` into decoded `(key, value)` pairs (Go `url.ParseQuery`).
pub fn parse_query(raw: String) -> Result<List<(String, String)>, String> {
    if rt::str_len(raw) == 0 {
        Ok([])
    } else {
        let pairs = string::split(raw, '&');
        parse_query_pairs(pairs, [])
    }
}

fn parse_query_pairs(pairs: List<String>, acc: List<(String, String)>) -> Result<List<(String, String)>, String> {
    match pairs {
        [] => Ok(list::rev(acc)),
        [part, ...rest] => {
            if rt::str_len(part) == 0 {
                parse_query_pairs(rest, acc)
            } else {
                match string::index_of(part, "=") {
                    None => match query_unescape(part) {
                        Ok(k) => parse_query_pairs(rest, rt::list_cons((k, ""), acc)),
                        Err(e) => Err(e),
                    },
                    Some(eq_idx) => {
                        let rk = rt::str_sub(part, 0, eq_idx);
                        let rv = rt::str_sub(part, eq_idx + 1, rt::str_len(part) - eq_idx - 1);
                        match (query_unescape(rk), query_unescape(rv)) {
                            (Ok(k), Ok(v)) => parse_query_pairs(rest, rt::list_cons((k, v), acc)),
                            (Err(e), _) => Err(e),
                            (_, Err(e)) => Err(e),
                        }
                    },
                }
            }
        },
    }
}

/// Encode `(key, value)` pairs into a `k1=v1&k2=v2` query string (Go `url.Values.Encode`).
pub fn encode_query(params: List<(String, String)>) -> String {
    let encoded = list::map(params, (kv) => {
        let (k, v) = kv;
        query_escape(k) ++ "=" ++ query_escape(v)
    });
    string::join("&", encoded)
}

/// Parse a URL string into structured fields (Go `url.Parse`).
pub fn parse(raw: String) -> Result<Url, String> {
    let trimmed = string::trim(raw);
    if rt::str_len(trimmed) == 0 {
        Err("empty URL")
    } else {
        // Extract fragment (#...)
        let (without_frag, fragment) = match string::index_of(trimmed, "#") {
            Some(idx) => (
                rt::str_sub(trimmed, 0, idx),
                rt::str_sub(trimmed, idx + 1, rt::str_len(trimmed) - idx - 1),
            ),
            None => (trimmed, ""),
        };

        // Extract query (?...)
        let (without_query, raw_query) = match string::index_of(without_frag, "?") {
            Some(idx) => (
                rt::str_sub(without_frag, 0, idx),
                rt::str_sub(without_frag, idx + 1, rt::str_len(without_frag) - idx - 1),
            ),
            None => (without_frag, ""),
        };

        // Extract scheme (scheme://...)
        match string::index_of(without_query, "://") {
            Some(sep_idx) => {
                let scheme = string::to_lower(rt::str_sub(without_query, 0, sep_idx));
                let after = rt::str_sub(without_query, sep_idx + 3, rt::str_len(without_query) - sep_idx - 3);
                let (authority, path) = match string::index_of(after, "/") {
                    Some(slash_idx) => (
                        rt::str_sub(after, 0, slash_idx),
                        rt::str_sub(after, slash_idx, rt::str_len(after) - slash_idx),
                    ),
                    None => (after, "/"),
                };
                match split_host_port(authority) {
                    Ok((host, port)) => Ok({
                        scheme: scheme,
                        host: host,
                        port: port,
                        path: path,
                        raw_query: raw_query,
                        fragment: fragment,
                    }),
                    Err(e) => Err(e),
                }
            },
            None => Ok({
                scheme: "",
                host: "",
                port: None,
                path: without_query,
                raw_query: raw_query,
                fragment: fragment,
            }),
        }
    }
}

fn split_host_port(authority: String) -> Result<(String, Option<Int>), String> {
    match string::index_of(authority, ":") {
        None => Ok((authority, None)),
        Some(colon_idx) => {
            let host = rt::str_sub(authority, 0, colon_idx);
            let port_str = rt::str_sub(authority, colon_idx + 1, rt::str_len(authority) - colon_idx - 1);
            match string::to_int(port_str) {
                Some(p) => if p >= 0 && p <= 65535 { Ok((host, Some(p))) } else { Err("port out of range: " ++ port_str) },
                None => Err("invalid port: " ++ port_str),
            }
        },
    }
}

/// Format a structured `Url` back into its string representation (Go `(*url.URL).String`).
pub fn to_string(u: Url) -> String {
    let buf = rt::buf_new(64);
    if rt::str_len(u.scheme) > 0 {
        rt::buf_push_str(buf, u.scheme);
        rt::buf_push_str(buf, "://");
    }
    if rt::str_len(u.host) > 0 {
        rt::buf_push_str(buf, u.host);
        match u.port {
            Some(p) => {
                rt::buf_push_char(buf, ':');
                rt::buf_push_str(buf, int_to_string(p));
            },
            None => (),
        }
    }
    rt::buf_push_str(buf, u.path);
    if rt::str_len(u.raw_query) > 0 {
        rt::buf_push_char(buf, '?');
        rt::buf_push_str(buf, u.raw_query);
    }
    if rt::str_len(u.fragment) > 0 {
        rt::buf_push_char(buf, '#');
        rt::buf_push_str(buf, u.fragment);
    }
    rt::buf_contents(buf)
}

/// Effective port for a URL (explicit port, or default 80 for http / 443 for https).
pub fn effective_port(u: Url) -> Int {
    match u.port {
        Some(p) => p,
        None => if u.scheme == "https" { 443 } else { 80 },
    }
}
