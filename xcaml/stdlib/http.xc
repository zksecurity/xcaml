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
                        Some(code) => Ok({
                            status: code,
                            status_text: if rt::str_len(reason) > 0 { reason } else { status_text(code) },
                            headers: parse_header_lines(hdr_lines),
                            body: body,
                        }),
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
