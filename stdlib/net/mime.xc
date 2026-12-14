// std::net::mime — MIME types, media type parser & multipart/form-data codec (Go `mime` + `mime/multipart`)

use std::list;
use std::string;

pub type FormPart = {
    name: String,
    filename: Option<String>,
    content_type: String,
    body: String,
};

/// Return the MIME type associated with a file extension (e.g. `".html"`, `".json"`, `".png"`).
pub fn type_by_extension(ext: String) -> Option<String> {
    let lower = string::to_lower(string::trim(ext));
    match lower {
        ".html" => Some("text/html; charset=utf-8"),
        ".htm" => Some("text/html; charset=utf-8"),
        ".css" => Some("text/css; charset=utf-8"),
        ".js" => Some("text/javascript; charset=utf-8"),
        ".mjs" => Some("text/javascript; charset=utf-8"),
        ".json" => Some("application/json"),
        ".xml" => Some("text/xml; charset=utf-8"),
        ".txt" => Some("text/plain; charset=utf-8"),
        ".csv" => Some("text/csv; charset=utf-8"),
        ".md" => Some("text/markdown; charset=utf-8"),
        ".png" => Some("image/png"),
        ".jpg" => Some("image/jpeg"),
        ".jpeg" => Some("image/jpeg"),
        ".gif" => Some("image/gif"),
        ".webp" => Some("image/webp"),
        ".svg" => Some("image/svg+xml"),
        ".ico" => Some("image/x-icon"),
        ".bmp" => Some("image/bmp"),
        ".avif" => Some("image/avif"),
        ".pdf" => Some("application/pdf"),
        ".wasm" => Some("application/wasm"),
        ".zip" => Some("application/zip"),
        ".gz" => Some("application/gzip"),
        ".gzip" => Some("application/gzip"),
        ".tar" => Some("application/x-tar"),
        ".mp3" => Some("audio/mpeg"),
        ".wav" => Some("audio/wav"),
        ".ogg" => Some("audio/ogg"),
        ".mp4" => Some("video/mp4"),
        ".webm" => Some("video/webm"),
        ".woff" => Some("font/woff"),
        ".woff2" => Some("font/woff2"),
        ".ttf" => Some("font/ttf"),
        ".otf" => Some("font/otf"),
        ".bin" => Some("application/octet-stream"),
        _ => None,
    }
}

fn is_ws(c: Char) -> Bool {
    c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

fn is_token_char(c: Char) -> Bool {
    let code = rt::char_code(c);
    if code <= 32 || code >= 127 {
        false
    } else {
        c != '(' && c != ')' && c != '<' && c != '>' && c != '@'
            && c != ',' && c != ';' && c != ':' && c != '\\' && c != '"'
            && c != '/' && c != '[' && c != ']' && c != '?' && c != '='
    }
}

fn skip_ws(s: String, start: Int) -> Int {
    let n = rt::str_len(s);
    let mut i = start;
    while i < n && is_ws(rt::str_get(s, i)) {
        i = i + 1;
    }
    i
}

fn valid_token(s: String) -> Bool {
    let n = rt::str_len(s);
    if n == 0 {
        false
    } else {
        let mut i = 0;
        let mut ok = true;
        while i < n && ok {
            if !is_token_char(rt::str_get(s, i)) {
                ok = false;
            }
            i = i + 1;
        }
        ok
    }
}

fn validate_media_base(base: String) -> Bool {
    match string::index_of(base, "/") {
        None => valid_token(base),
        Some(idx) => {
            let major = rt::str_sub(base, 0, idx);
            let minor = rt::str_sub(base, idx + 1, rt::str_len(base) - idx - 1);
            valid_token(major) && valid_token(minor)
        },
    }
}

/// Parse a MIME media type and optional parameters (Go `mime.ParseMediaType`).
/// Example: `"multipart/form-data; boundary=abc123"` -> `Ok(("multipart/form-data", [("boundary", "abc123")]))`.
pub fn parse_media_type(header: String) -> Result<(String, List<(String, String)>), String> {
    let n = rt::str_len(header);
    let base_end = match string::index_of(header, ";") {
        Some(idx) => idx,
        None => n,
    };
    let raw_base = string::trim(rt::str_sub(header, 0, base_end));
    let base = string::to_lower(raw_base);
    if !validate_media_base(base) {
        Err("invalid media type: " ++ header)
    } else {
        let mut pos = base_end;
        let mut params: List<(String, String)> = [];
        let mut err_msg = "";
        while pos < n && rt::str_len(err_msg) == 0 {
            // Skip ';' and whitespace
            if rt::str_get(header, pos) == ';' {
                pos = pos + 1;
            }
            pos = skip_ws(header, pos);
            if pos < n {
                // Parse attribute token
                let key_start = pos;
                while pos < n && is_token_char(rt::str_get(header, pos)) {
                    pos = pos + 1;
                }
                let key = string::to_lower(rt::str_sub(header, key_start, pos - key_start));
                pos = skip_ws(header, pos);
                if rt::str_len(key) == 0 || pos >= n || rt::str_get(header, pos) != '=' {
                    err_msg = "invalid media type parameter in: " ++ header;
                } else {
                    pos = skip_ws(header, pos + 1);
                    if pos >= n {
                        err_msg = "missing media type parameter value for: " ++ key;
                    } else if rt::str_get(header, pos) == '"' {
                        // Quoted string value
                        pos = pos + 1;
                        let buf = rt::buf_new(32);
                        let mut closed = false;
                        while pos < n && !closed {
                            let c = rt::str_get(header, pos);
                            if c == '"' {
                                closed = true;
                                pos = pos + 1;
                            } else if c == '\\' {
                                if pos + 1 < n {
                                    rt::buf_push_char(buf, rt::str_get(header, pos + 1));
                                    pos = pos + 2;
                                } else {
                                    pos = n;
                                }
                            } else {
                                rt::buf_push_char(buf, c);
                                pos = pos + 1;
                            }
                        }
                        if !closed {
                            err_msg = "unterminated quoted parameter value for: " ++ key;
                        } else {
                            params = rt::list_cons((key, rt::buf_contents(buf)), params);
                            pos = skip_ws(header, pos);
                            if pos < n && rt::str_get(header, pos) != ';' {
                                err_msg = "expected ';' after quoted parameter value";
                            }
                        }
                    } else {
                        // Unquoted token value
                        let val_start = pos;
                        while pos < n && rt::str_get(header, pos) != ';' && !is_ws(rt::str_get(header, pos)) {
                            pos = pos + 1;
                        }
                        let val = rt::str_sub(header, val_start, pos - val_start);
                        if rt::str_len(val) == 0 {
                            err_msg = "empty parameter value for: " ++ key;
                        } else {
                            params = rt::list_cons((key, val), params);
                            pos = skip_ws(header, pos);
                            if pos < n && rt::str_get(header, pos) != ';' {
                                err_msg = "expected ';' after parameter value";
                            }
                        }
                    }
                }
            }
        }
        if rt::str_len(err_msg) > 0 {
            Err(err_msg)
        } else {
            Ok((base, list::rev(params)))
        }
    }
}

fn find_sub_from(haystack: String, needle: String, start: Int) -> Option<Int> {
    let hlen = rt::str_len(haystack);
    let nlen = rt::str_len(needle);
    if nlen == 0 {
        Some(start)
    } else if start < 0 || start + nlen > hlen {
        None
    } else {
        let mut i = start;
        let mut found = -1;
        while i + nlen <= hlen && found < 0 {
            if rt::str_sub(haystack, i, nlen) == needle {
                found = i;
            } else {
                i = i + 1;
            }
        }
        if found < 0 { None } else { Some(found) }
    }
}

fn param_get(params: List<(String, String)>, target: String) -> Option<String> {
    match params {
        [] => None,
        [(k, v), ..rest] => if k == target { Some(v) } else { param_get(rest, target) },
    }
}

fn header_lookup(headers: List<(String, String)>, target: String) -> Option<String> {
    match headers {
        [] => None,
        [(k, v), ..rest] => {
            if string::to_lower(k) == target { Some(v) }
            else { header_lookup(rest, target) }
        },
    }
}

fn parse_part_headers(raw_head: String) -> List<(String, String)> {
    let lines = string::lines(string::replace(raw_head, "\r\n", "\n"));
    let mut cur = lines;
    let mut acc: List<(String, String)> = [];
    let mut running = true;
    while running {
        match cur {
            [] => { running = false; },
            [line, ..rest] => {
                cur = rest;
                let clean = string::trim(line);
                if rt::str_len(clean) > 0 {
                    match string::index_of(clean, ":") {
                        Some(idx) => {
                            let k = string::trim(rt::str_sub(clean, 0, idx));
                            let v = string::trim(rt::str_sub(clean, idx + 1, rt::str_len(clean) - idx - 1));
                            acc = rt::list_cons((k, v), acc);
                        },
                        None => (),
                    }
                }
            },
        }
    }
    list::rev(acc)
}

fn parse_single_part(raw_part: String) -> Result<FormPart, String> {
    let (raw_head, part_body) = match string::index_of(raw_part, "\r\n\r\n") {
        Some(idx) => (
            rt::str_sub(raw_part, 0, idx),
            rt::str_sub(raw_part, idx + 4, rt::str_len(raw_part) - idx - 4),
        ),
        None => match string::index_of(raw_part, "\n\n") {
            Some(idx) => (
                rt::str_sub(raw_part, 0, idx),
                rt::str_sub(raw_part, idx + 2, rt::str_len(raw_part) - idx - 2),
            ),
            None => (raw_part, ""),
        },
    };
    let headers = parse_part_headers(raw_head);
    let content_type = match header_lookup(headers, "content-type") {
        Some(ct) => ct,
        None => "text/plain",
    };
    match header_lookup(headers, "content-disposition") {
        None => Ok({
            name: "",
            filename: None,
            content_type: content_type,
            body: part_body,
        }),
        Some(cd) => {
            match parse_media_type(cd) {
                Err(e) => Err("invalid Content-Disposition: " ++ e),
                Ok((_, params)) => {
                    let name = match param_get(params, "name") {
                        Some(v) => v,
                        None => "",
                    };
                    let filename = param_get(params, "filename");
                    Ok({
                        name: name,
                        filename: filename,
                        content_type: content_type,
                        body: part_body,
                    })
                },
            }
        },
    }
}

fn is_boundary_end(s: String, after_delim: Int) -> Bool {
    let n = rt::str_len(s);
    if after_delim >= n {
        true
    } else {
        let c = rt::str_get(s, after_delim);
        c == '\r' || c == '\n' || c == ' ' || c == '\t'
            || (after_delim + 2 <= n && rt::str_sub(s, after_delim, 2) == "--")
    }
}

fn find_next_boundary(body: String, delim: String, start: Int) -> Option<(Int, Int)> {
    // Returns Some((part_end_idx, delim_start_idx)) for the next line-aligned boundary.
    let dlen = rt::str_len(delim);
    let mut search = start;
    let mut result: Option<(Int, Int)> = None;
    let mut done = false;
    while !done {
        match find_sub_from(body, delim, search) {
            None => {
                done = true;
            },
            Some(idx) => {
                let after = idx + dlen;
                let line_ok = if idx >= 2 && rt::str_sub(body, idx - 2, 2) == "\r\n" {
                    Some(idx - 2)
                } else if idx >= 1 && rt::str_get(body, idx - 1) == '\n' {
                    Some(idx - 1)
                } else {
                    None
                };
                match line_ok {
                    Some(part_end) => {
                        if is_boundary_end(body, after) {
                            result = Some((part_end, idx));
                            done = true;
                        } else {
                            search = idx + 1;
                        }
                    },
                    None => {
                        search = idx + 1;
                    },
                }
            },
        }
    }
    result
}

fn skip_boundary_eol(body: String, pos: Int) -> Int {
    let n = rt::str_len(body);
    let mut i = pos;
    while i < n && (rt::str_get(body, i) == ' ' || rt::str_get(body, i) == '\t') {
        i = i + 1;
    }
    if i + 2 <= n && rt::str_sub(body, i, 2) == "\r\n" {
        i + 2
    } else if i < n && rt::str_get(body, i) == '\n' {
        i + 1
    } else {
        i
    }
}

/// Parse an RFC 2046 / RFC 7578 `multipart/form-data` body using the given `boundary`.
pub fn parse_multipart(body: String, boundary: String) -> Result<List<FormPart>, String> {
    if rt::str_len(boundary) == 0 {
        Err("empty multipart boundary")
    } else {
        let delim = "--" ++ boundary;
        let dlen = rt::str_len(delim);
        let blen = rt::str_len(body);
        // Locate opening boundary (at start of body or after a newline)
        let first_idx_opt = if blen >= dlen && rt::str_sub(body, 0, dlen) == delim && is_boundary_end(body, dlen) {
            Some(0)
        } else {
            match find_next_boundary(body, delim, 0) {
                Some((_, idx)) => Some(idx),
                None => None,
            }
        };
        match first_idx_opt {
            None => Err("multipart boundary not found: " ++ boundary),
            Some(first_idx) => {
                let mut pos = first_idx + dlen;
                if pos + 2 <= blen && rt::str_sub(body, pos, 2) == "--" {
                    Ok([])
                } else {
                    pos = skip_boundary_eol(body, pos);
                    let mut parts: List<FormPart> = [];
                    let mut err_msg = "";
                    let mut finished = false;
                    while !finished && rt::str_len(err_msg) == 0 {
                        match find_next_boundary(body, delim, pos) {
                            None => {
                                err_msg = "missing closing multipart boundary";
                            },
                            Some((part_end, next_delim_idx)) => {
                                let raw_part = if part_end >= pos {
                                    rt::str_sub(body, pos, part_end - pos)
                                } else {
                                    ""
                                };
                                match parse_single_part(raw_part) {
                                    Err(e) => {
                                        err_msg = e;
                                    },
                                    Ok(part) => {
                                        parts = rt::list_cons(part, parts);
                                        let after = next_delim_idx + dlen;
                                        if after + 2 <= blen && rt::str_sub(body, after, 2) == "--" {
                                            finished = true;
                                        } else {
                                            pos = skip_boundary_eol(body, after);
                                        }
                                    },
                                }
                            },
                        }
                    }
                    if rt::str_len(err_msg) > 0 {
                        Err(err_msg)
                    } else {
                        Ok(list::rev(parts))
                    }
                }
            },
        }
    }
}

fn escape_quoted(s: String) -> String {
    let n = rt::str_len(s);
    let buf = rt::buf_new(n + 8);
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        if c == '"' || c == '\\' {
            rt::buf_push_char(buf, '\\');
        }
        rt::buf_push_char(buf, c);
        i = i + 1;
    }
    rt::buf_contents(buf)
}

/// Serialize `FormPart` values into an RFC 2046 / RFC 7578 `multipart/form-data` body.
pub fn format_multipart(parts: List<FormPart>, boundary: String) -> String {
    let buf = rt::buf_new(256);
    list::for_each(parts, (part) => {
        rt::buf_push_str(buf, "--");
        rt::buf_push_str(buf, boundary);
        rt::buf_push_str(buf, "\r\nContent-Disposition: form-data; name=\"");
        rt::buf_push_str(buf, escape_quoted(part.name));
        rt::buf_push_char(buf, '"');
        match part.filename {
            Some(fname) => {
                rt::buf_push_str(buf, "; filename=\"");
                rt::buf_push_str(buf, escape_quoted(fname));
                rt::buf_push_char(buf, '"');
            },
            None => (),
        }
        rt::buf_push_str(buf, "\r\n");
        if rt::str_len(part.content_type) > 0 {
            rt::buf_push_str(buf, "Content-Type: ");
            rt::buf_push_str(buf, part.content_type);
            rt::buf_push_str(buf, "\r\n");
        }
        rt::buf_push_str(buf, "\r\n");
        rt::buf_push_str(buf, part.body);
        rt::buf_push_str(buf, "\r\n");
    });
    rt::buf_push_str(buf, "--");
    rt::buf_push_str(buf, boundary);
    rt::buf_push_str(buf, "--\r\n");
    rt::buf_contents(buf)
}
