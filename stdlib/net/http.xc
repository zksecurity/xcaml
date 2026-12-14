// std::http — HTTP/1.1 client, server & message parser in pure XCaml (Go `net/http`)

use std::list;
use std::net;
use std::string;
use std::url;

pub type Request = {
    method: String,
    path: String,
    headers: List<(String, String)>,
    body: String,
};

pub type Response = {
    status: Int,
    status_text: String,
    headers: List<(String, String)>,
    body: String,
};

/// Standard HTTP reason phrase for common status codes (Go `http.StatusText`).
pub fn status_text(code: Int) -> String {
    match code {
        200 => "OK",
        201 => "Created",
        204 => "No Content",
        301 => "Moved Permanently",
        302 => "Found",
        304 => "Not Modified",
        400 => "Bad Request",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        409 => "Conflict",
        429 => "Too Many Requests",
        500 => "Internal Server Error",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        _ => "Unknown",
    }
}

/// Case-insensitive HTTP header lookup (Go `http.Header.Get`).
pub fn header_get(headers: List<(String, String)>, name: String) -> Option<String> {
    let target = string::to_lower(name);
    header_get_aux(headers, target)
}

fn header_get_aux(headers: List<(String, String)>, target: String) -> Option<String> {
    match headers {
        [] => None,
        [(k, v), ...rest] => {
            if string::to_lower(k) == target { Some(v) }
            else { header_get_aux(rest, target) }
        },
    }
}

/// Construct a plain-text HTTP response.
pub fn text_response(status: Int, body: String) -> Response {
    {
        status: status,
        status_text: status_text(status),
        headers: [("Content-Type", "text/plain; charset=utf-8")],
        body: body,
    }
}

/// Construct a JSON HTTP response.
pub fn json_response(status: Int, body: String) -> Response {
    {
        status: status,
        status_text: status_text(status),
        headers: [("Content-Type", "application/json; charset=utf-8")],
        body: body,
    }
}

fn parse_header_lines(lines: List<String>) -> List<(String, String)> {
    list::rev(parse_header_lines_acc(lines, []))
}

fn parse_header_lines_acc(lines: List<String>, acc: List<(String, String)>) -> List<(String, String)> {
    match lines {
        [] => acc,
        [line, ...rest] => {
            let clean = string::trim(line);
            if rt::str_len(clean) == 0 {
                parse_header_lines_acc(rest, acc)
            } else {
                match string::index_of(clean, ":") {
                    Some(idx) => {
                        let k = string::trim(rt::str_sub(clean, 0, idx));
                        let v = string::trim(rt::str_sub(clean, idx + 1, rt::str_len(clean) - idx - 1));
                        parse_header_lines_acc(rest, rt::list_cons((k, v), acc))
                    },
                    None => parse_header_lines_acc(rest, acc),
                }
            }
        },
    }
}

/// Parse raw HTTP/1.1 request bytes into a structured `Request`.
pub fn parse_request(raw: String) -> Result<Request, String> {
    let (head, body) = match string::index_of(raw, "\r\n\r\n") {
        Some(idx) => (
            rt::str_sub(raw, 0, idx),
            rt::str_sub(raw, idx + 4, rt::str_len(raw) - idx - 4),
        ),
        None => (raw, ""),
    };
    let lines = string::lines(string::replace(head, "\r\n", "\n"));
    match lines {
        [] => Err("empty HTTP request"),
        [req_line, ...hdr_lines] => {
            let parts = string::split(string::trim(req_line), ' ');
            match parts {
                [method, path, ..._] => Ok({
                    method: method,
                    path: path,
                    headers: parse_header_lines(hdr_lines),
                    body: body,
                }),
                _ => Err("malformed HTTP request line: " ++ req_line),
            }
        },
    }
}

/// Parse raw HTTP/1.1 response bytes into a structured `Response`.
pub fn parse_response(raw: String) -> Result<Response, String> {
    let (head, body) = match string::index_of(raw, "\r\n\r\n") {
        Some(idx) => (
            rt::str_sub(raw, 0, idx),
            rt::str_sub(raw, idx + 4, rt::str_len(raw) - idx - 4),
        ),
        None => (raw, ""),
    };
    let lines = string::lines(string::replace(head, "\r\n", "\n"));
    match lines {
        [] => Err("empty HTTP response"),
        [status_line, ...hdr_lines] => {
            let clean = string::trim(status_line);
            match string::index_of(clean, " ") {
                None => Err("malformed HTTP status line: " ++ clean),
                Some(sp1) => {
                    let after_ver = rt::str_sub(clean, sp1 + 1, rt::str_len(clean) - sp1 - 1);
                    let (code_str, reason) = match string::index_of(after_ver, " ") {
                        Some(sp2) => (
                            rt::str_sub(after_ver, 0, sp2),
                            rt::str_sub(after_ver, sp2 + 1, rt::str_len(after_ver) - sp2 - 1),
                        ),
                        None => (after_ver, ""),
                    };
                    match string::to_int(code_str) {
                        Some(code) => {
                            let headers = parse_header_lines(hdr_lines);
                            let decoded_res = match header_get(headers, "Transfer-Encoding") {
                                Some(te) => {
                                    if string::contains(string::to_lower(te), "chunked") {
                                        decode_chunked(body)
                                    } else {
                                        Ok(body)
                                    }
                                },
                                None => Ok(body),
                            };
                            match decoded_res {
                                Err(e) => Err(e),
                                Ok(final_body) => Ok({
                                    status: code,
                                    status_text: if rt::str_len(reason) > 0 { reason } else { status_text(code) },
                                    headers: headers,
                                    body: final_body,
                                }),
                            }
                        },
                        None => Err("invalid HTTP status code: " ++ code_str),
                    }
                },
            }
        },
    }
}

/// Serialize a `Response` into valid HTTP/1.1 wire bytes.
pub fn format_response(resp: Response) -> String {
    let buf = rt::buf_new(128 + rt::str_len(resp.body));
    let reason = if rt::str_len(resp.status_text) > 0 { resp.status_text } else { status_text(resp.status) };
    rt::buf_push_str(buf, "HTTP/1.1 " ++ int_to_string(resp.status) ++ " " ++ reason ++ "\r\n");
    list::for_each(resp.headers, (kv) => {
        let (k, v) = kv;
        rt::buf_push_str(buf, k ++ ": " ++ v ++ "\r\n");
    });
    match header_get(resp.headers, "Content-Length") {
        Some(_) => (),
        None => rt::buf_push_str(buf, "Content-Length: " ++ int_to_string(rt::str_len(resp.body)) ++ "\r\n"),
    }
    rt::buf_push_str(buf, "Connection: close\r\n\r\n");
    rt::buf_push_str(buf, resp.body);
    rt::buf_contents(buf)
}

/// Send an HTTP/1.1 request to a URL (Go `http.Client.Do`).
pub fn request(method: String, raw_url: String, headers: List<(String, String)>, body: String) -> Result<Response, String> {
    match url::parse(raw_url) {
        Err(e) => Err(e),
        Ok(u) => {
            if u.scheme == "https" {
                Err("std::http currently supports plain HTTP/1.1 (TLS is not yet built in)")
            } else if rt::str_len(u.host) == 0 {
                Err("missing host in URL: " ++ raw_url)
            } else {
                let port = url::effective_port(u);
                let target = if rt::str_len(u.raw_query) > 0 { u.path ++ "?" ++ u.raw_query } else { u.path };
                let buf = rt::buf_new(128 + rt::str_len(body));
                rt::buf_push_str(buf, method ++ " " ++ target ++ " HTTP/1.1\r\n");
                rt::buf_push_str(buf, "Host: " ++ u.host ++ "\r\n");
                rt::buf_push_str(buf, "User-Agent: xcaml-http/0.1\r\n");
                list::for_each(headers, (kv) => {
                    let (k, v) = kv;
                    rt::buf_push_str(buf, k ++ ": " ++ v ++ "\r\n");
                });
                if rt::str_len(body) > 0 {
                    rt::buf_push_str(buf, "Content-Length: " ++ int_to_string(rt::str_len(body)) ++ "\r\n");
                }
                rt::buf_push_str(buf, "Connection: close\r\n\r\n");
                rt::buf_push_str(buf, body);

                match net::tcp_connect(u.host, port) {
                    Err(e) => Err(e),
                    Ok(stream) => {
                        match net::tcp_write(stream, rt::buf_contents(buf)) {
                            Err(e) => { net::tcp_close(stream); Err(e) },
                            Ok(_) => {
                                let raw_res = net::tcp_read_all(stream);
                                net::tcp_close(stream);
                                match raw_res {
                                    Ok(raw) => parse_response(raw),
                                    Err(e) => Err(e),
                                }
                            },
                        }
                    },
                }
            }
        },
    }
}

/// Convenience HTTP/1.1 GET (Go `http.Get`).
pub fn get(raw_url: String) -> Result<Response, String> {
    request("GET", raw_url, [], "")
}

/// Convenience HTTP/1.1 POST (Go `http.Post`).
pub fn post(raw_url: String, content_type: String, body: String) -> Result<Response, String> {
    request("POST", raw_url, [("Content-Type", content_type)], body)
}

/// Accept and handle a single HTTP/1.1 connection on an open `TcpListener`.
pub fn serve_once(listener: net::TcpListener, handler: fn(Request) -> Response) -> Result<Unit, String> {
    match net::tcp_accept(listener) {
        Err(e) => Err(e),
        Ok(conn) => {
            match net::tcp_read(conn, 65536) {
                Err(e) => { net::tcp_close(conn); Err(e) },
                Ok(raw) => {
                    let resp = match parse_request(raw) {
                        Ok(req) => handler(req),
                        Err(err) => text_response(400, "Bad Request: " ++ err),
                    };
                    let _ = net::tcp_write(conn, format_response(resp));
                    net::tcp_close(conn);
                    Ok(())
                },
            }
        },
    }
}

/// Accept and handle HTTP/1.1 connections in a loop until the listener returns an error.
pub fn serve(listener: net::TcpListener, handler: fn(Request) -> Response) -> Result<Unit, String> {
    let mut err_res: Option<String> = None;
    let mut running = true;
    while running {
        match serve_once(listener, handler) {
            Ok(_) => (),
            Err(e) => {
                err_res = Some(e);
                running = false;
            },
        }
    }
    match err_res {
        Some(e) => Err(e),
        None => Ok(()),
    }
}

// ======================================================================
// RFC 9112 Chunked Transfer-Encoding Decoder
// ======================================================================

fn find_crlf_from(s: String, start: Int) -> Option<Int> {
    let n = rt::str_len(s);
    let mut i = start;
    let mut found = -1;
    while i + 1 < n && found < 0 {
        if rt::str_get(s, i) == '\r' && rt::str_get(s, i + 1) == '\n' {
            found = i;
        } else {
            i = i + 1;
        }
    }
    if found < 0 { None } else { Some(found) }
}

fn parse_hex_size(s: String) -> Option<Int> {
    let clean = string::trim(s);
    let n = rt::str_len(clean);
    if n == 0 {
        None
    } else {
        let mut i = 0;
        let mut acc = 0;
        let mut ok = true;
        while i < n && ok {
            let code = rt::char_code(rt::str_get(clean, i));
            let d = if code >= 48 && code <= 57 { code - 48 }
                else if code >= 65 && code <= 70 { code - 55 }
                else if code >= 97 && code <= 102 { code - 87 }
                else { -1 };
            if d < 0 {
                ok = false;
            } else {
                acc = acc * 16 + d;
            }
            i = i + 1;
        }
        if ok { Some(acc) } else { None }
    }
}

/// Decode an RFC 9112 `Transfer-Encoding: chunked` HTTP message body.
pub fn decode_chunked(body: String) -> Result<String, String> {
    let n = rt::str_len(body);
    let buf = rt::buf_new(n);
    let mut pos = 0;
    let mut done = false;
    let mut err_msg = "";
    while !done && rt::str_len(err_msg) == 0 {
        match find_crlf_from(body, pos) {
            None => {
                err_msg = "missing CRLF after chunk size";
            },
            Some(crlf_idx) => {
                let raw_line = rt::str_sub(body, pos, crlf_idx - pos);
                let size_part = match string::index_of(raw_line, ";") {
                    Some(semi) => rt::str_sub(raw_line, 0, semi),
                    None => raw_line,
                };
                match parse_hex_size(size_part) {
                    None => {
                        err_msg = "invalid chunk size: " ++ raw_line;
                    },
                    Some(chunk_len) => {
                        pos = crlf_idx + 2;
                        if chunk_len == 0 {
                            done = true;
                        } else if chunk_len > n - pos {
                            err_msg = "truncated chunk data";
                        } else {
                            rt::buf_push_str(buf, rt::str_sub(body, pos, chunk_len));
                            pos = pos + chunk_len;
                            if pos + 2 > n || rt::str_sub(body, pos, 2) != "\r\n" {
                                err_msg = "missing CRLF after chunk data";
                            } else {
                                pos = pos + 2;
                            }
                        }
                    },
                }
            },
        }
    }
    if rt::str_len(err_msg) > 0 {
        Err(err_msg)
    } else {
        Ok(rt::buf_contents(buf))
    }
}

// ======================================================================
// HTTP Cookies (RFC 6265)
// ======================================================================

pub type Cookie = {
    name: String,
    value: String,
    path: String,
    http_only: Bool,
    secure: Bool,
};

/// Parse a `Cookie` request header value into `(name, value)` pairs.
pub fn parse_cookies(header_val: String) -> List<(String, String)> {
    let parts = string::split(header_val, ';');
    let mut cur = parts;
    let mut acc: List<(String, String)> = [];
    let mut running = true;
    while running {
        match cur {
            [] => { running = false; },
            [seg, ..rest] => {
                cur = rest;
                let clean = string::trim(seg);
                if rt::str_len(clean) > 0 {
                    match string::index_of(clean, "=") {
                        Some(eq) => {
                            let k = string::trim(rt::str_sub(clean, 0, eq));
                            let raw_v = string::trim(rt::str_sub(clean, eq + 1, rt::str_len(clean) - eq - 1));
                            let vlen = rt::str_len(raw_v);
                            let v = if vlen >= 2 && rt::str_get(raw_v, 0) == '"' && rt::str_get(raw_v, vlen - 1) == '"' {
                                rt::str_sub(raw_v, 1, vlen - 2)
                            } else {
                                raw_v
                            };
                            if rt::str_len(k) > 0 {
                                acc = rt::list_cons((k, v), acc);
                            }
                        },
                        None => (),
                    }
                }
            },
        }
    }
    list::rev(acc)
}

/// Format a `Cookie` as a `Set-Cookie` response header value.
pub fn format_set_cookie(c: Cookie) -> String {
    let buf = rt::buf_new(64);
    rt::buf_push_str(buf, c.name);
    rt::buf_push_char(buf, '=');
    rt::buf_push_str(buf, c.value);
    if rt::str_len(c.path) > 0 {
        rt::buf_push_str(buf, "; Path=");
        rt::buf_push_str(buf, c.path);
    }
    if c.http_only {
        rt::buf_push_str(buf, "; HttpOnly");
    }
    if c.secure {
        rt::buf_push_str(buf, "; Secure");
    }
    rt::buf_contents(buf)
}

// ======================================================================
// HTTP Router (Go `http.ServeMux` style with `:param` path extraction)
// ======================================================================

pub type Route = {
    method: String,
    pattern: String,
    handler: fn(Request, List<(String, String)>) -> Response,
};

pub type Router = {
    mut routes: List<Route>,
};

/// Create an empty HTTP `Router`.
pub fn router_new() -> Router {
    { routes: [] }
}

/// Register a route on `r` matching `method` and `pattern` (supports `:param` segments).
pub fn router_add(
    r: Router,
    method: String,
    pattern: String,
    handler: fn(Request, List<(String, String)>) -> Response,
) -> Unit {
    let route: Route = {
        method: string::to_upper(method),
        pattern: pattern,
        handler: handler,
    };
    r.routes = list::append(r.routes, [route]);
}

/// Register a `GET` route on `r`.
pub fn router_get(
    r: Router,
    pattern: String,
    handler: fn(Request, List<(String, String)>) -> Response,
) -> Unit {
    router_add(r, "GET", pattern, handler)
}

/// Register a `POST` route on `r`.
pub fn router_post(
    r: Router,
    pattern: String,
    handler: fn(Request, List<(String, String)>) -> Response,
) -> Unit {
    router_add(r, "POST", pattern, handler)
}

fn split_path_segments(path: String) -> List<String> {
    let no_query = match string::index_of(path, "?") {
        Some(idx) => rt::str_sub(path, 0, idx),
        None => path,
    };
    let no_frag = match string::index_of(no_query, "#") {
        Some(idx) => rt::str_sub(no_query, 0, idx),
        None => no_query,
    };
    list::filter(string::split(no_frag, '/'), (seg) => rt::str_len(seg) > 0)
}

fn match_segments(
    pat_segs: List<String>,
    req_segs: List<String>,
    acc: List<(String, String)>,
) -> Option<List<(String, String)>> {
    match (pat_segs, req_segs) {
        ([], []) => Some(list::rev(acc)),
        ([p, ..prest], [s, ..srest]) => {
            if string::starts_with(p, ":") && rt::str_len(p) > 1 {
                let param_name = rt::str_sub(p, 1, rt::str_len(p) - 1);
                match_segments(prest, srest, rt::list_cons((param_name, s), acc))
            } else if p == s {
                match_segments(prest, srest, acc)
            } else {
                None
            }
        },
        _ => None,
    }
}

fn dispatch_routes(routes: List<Route>, req: Request, req_method: String, req_segs: List<String>) -> Response {
    match routes {
        [] => text_response(404, "Not Found"),
        [route, ..rest] => {
            let method_ok = route.method == "*" || route.method == req_method;
            if method_ok {
                let pat_segs = split_path_segments(route.pattern);
                match match_segments(pat_segs, req_segs, []) {
                    Some(params) => {
                        let h = route.handler;
                        h(req, params)
                    },
                    None => dispatch_routes(rest, req, req_method, req_segs),
                }
            } else {
                dispatch_routes(rest, req, req_method, req_segs)
            }
        },
    }
}

/// Dispatch an HTTP `Request` against registered routes in `r`, returning 404 if unmatched.
pub fn router_dispatch(r: Router, req: Request) -> Response {
    let req_method = string::to_upper(req.method);
    let req_segs = split_path_segments(req.path);
    dispatch_routes(r.routes, req, req_method, req_segs)
}
