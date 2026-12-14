/// Standard library `std::encoding::pem` — RFC 7468 / Go `encoding/pem`
/// Privacy-Enhanced Mail block encoder and decoder in pure XCaml.
use std::encoding::codec;
use std::list;
use std::string;

pub type PemBlock = {
    block_type: String,
    headers: List<(String, String)>,
    bytes: String,
};

let begin_prefix: String = "-----BEGIN ";
let end_prefix: String = "-----END ";
let dash_suffix: String = "-----";

/// Encodes a `PemBlock` with standard 64-character base64 line wrapping.
pub fn encode(block: PemBlock) -> String {
    let b64 = codec::base64_encode(block.bytes);
    let b64_len = string::length(b64);
    let buf = rt::buf_new(b64_len + 128);

    rt::buf_push_str(buf, begin_prefix);
    rt::buf_push_str(buf, block.block_type);
    rt::buf_push_str(buf, "-----\n");

    if !list::is_empty(block.headers) {
        list::for_each(block.headers, (kv) => {
            let (k, v) = kv;
            rt::buf_push_str(buf, k);
            rt::buf_push_str(buf, ": ");
            rt::buf_push_str(buf, v);
            rt::buf_push_char(buf, '\n');
        });
        rt::buf_push_char(buf, '\n');
    }

    let mut i = 0;
    while i < b64_len {
        let take = if i + 64 <= b64_len { 64 } else { b64_len - i };
        rt::buf_push_str(buf, rt::str_sub(b64, i, take));
        rt::buf_push_char(buf, '\n');
        i = i + take;
    }

    rt::buf_push_str(buf, end_prefix);
    rt::buf_push_str(buf, block.block_type);
    rt::buf_push_str(buf, "-----\n");
    rt::buf_contents(buf)
}

fn next_line(src: String, pos: Int) -> (String, Int) {
    let n = string::length(src);
    let mut i = pos;
    while i < n && rt::str_get(src, i) != '\n' {
        i = i + 1;
    }
    let raw_end = if i > pos && rt::str_get(src, i - 1) == '\r' { i - 1 } else { i };
    let line = rt::str_sub(src, pos, raw_end - pos);
    let next = if i < n { i + 1 } else { n };
    (line, next)
}

fn trim_right_ws(s: String) -> String {
    let mut end = string::length(s);
    while end > 0 {
        let c = rt::str_get(s, end - 1);
        if c == ' ' || c == '\t' || c == '\r' {
            end = end - 1;
        } else {
            end = -end;
        }
    }
    let final_end = if end < 0 { -end } else { end };
    rt::str_sub(s, 0, final_end)
}

fn parse_marker(line: String, prefix: String) -> Option<String> {
    let trimmed = trim_right_ws(line);
    let plen = string::length(prefix);
    let slen = string::length(dash_suffix);
    let tlen = string::length(trimmed);
    if tlen > plen + slen
        && string::starts_with(trimmed, prefix)
        && string::ends_with(trimmed, dash_suffix)
    {
        let label = rt::str_sub(trimmed, plen, tlen - plen - slen);
        if string::is_empty(label) { None } else { Some(label) }
    } else {
        None
    }
}

fn strip_whitespace(s: String) -> String {
    let n = string::length(s);
    let buf = rt::buf_new(n);
    let mut i = 0;
    while i < n {
        let c = rt::str_get(s, i);
        if c != ' ' && c != '\t' && c != '\r' && c != '\n' {
            rt::buf_push_char(buf, c);
        }
        i = i + 1;
    }
    rt::buf_contents(buf)
}

fn find_begin(src: String, start: Int) -> Option<(String, Int)> {
    let n = string::length(src);
    let mut pos = start;
    let mut found: Option<(String, Int)> = None;
    let mut searching = true;
    while pos < n && searching {
        let (line, next) = next_line(src, pos);
        match parse_marker(line, begin_prefix) {
            Some(label) => {
                found = Some((label, next));
                searching = false;
            },
            None => {
                pos = next;
            },
        }
    }
    found
}

/// Decodes the next PEM block from `input`, returning `(block, rest)`.
pub fn decode(input: String) -> Result<(PemBlock, String), String> {
    match find_begin(input, 0) {
        None => Err("no PEM block found"),
        Some((block_type, body_start)) => {
            let n = string::length(input);
            let mut pos = body_start;
            let mut headers_rev: List<(String, String)> = [];
            let mut reading_headers = true;

            while pos < n && reading_headers {
                let (line, next) = next_line(input, pos);
                if string::is_empty(string::trim(line)) {
                    if !list::is_empty(headers_rev) {
                        pos = next;
                    }
                    reading_headers = false;
                } else {
                    match string::index_of(line, ":") {
                        Some(colon) => {
                            let k = string::trim(rt::str_sub(line, 0, colon));
                            let v = string::trim(rt::str_sub(line, colon + 1, string::length(line) - colon - 1));
                            headers_rev = list::cons((k, v), headers_rev);
                            pos = next;
                        },
                        None => {
                            reading_headers = false;
                        },
                    }
                }
            }

            let b64_buf = rt::buf_new(256);
            let mut found_end = false;
            let mut err_msg = "";
            let mut rest_pos = n;

            while pos < n && !found_end && err_msg == "" {
                let (line, next) = next_line(input, pos);
                match parse_marker(line, end_prefix) {
                    Some(end_type) => {
                        if end_type != block_type {
                            err_msg = "PEM end label mismatch: expected " ++ block_type ++ ", got " ++ end_type;
                        } else {
                            found_end = true;
                            rest_pos = next;
                        }
                    },
                    None => {
                        rt::buf_push_str(b64_buf, strip_whitespace(line));
                        pos = next;
                    },
                }
            }

            if err_msg != "" {
                Err(err_msg)
            } else if !found_end {
                Err("unterminated PEM block: missing END " ++ block_type)
            } else {
                let b64_str = rt::buf_contents(b64_buf);
                match codec::base64_decode(b64_str) {
                    Err(e) => Err("invalid PEM base64 payload: " ++ e),
                    Ok(raw) => {
                        let rest = if rest_pos < n {
                            rt::str_sub(input, rest_pos, n - rest_pos)
                        } else {
                            ""
                        };
                        let blk = {
                            block_type: block_type,
                            headers: list::rev(headers_rev),
                            bytes: raw,
                        };
                        Ok((blk, rest))
                    },
                }
            }
        },
    }
}

fn decode_all_acc(src: String, acc: List<PemBlock>) -> Result<List<PemBlock>, String> {
    match find_begin(src, 0) {
        None => Ok(list::rev(acc)),
        Some(_) =>
            match decode(src) {
                Err(e) => Err(e),
                Ok((blk, rest)) => decode_all_acc(rest, list::cons(blk, acc)),
            },
    }
}

/// Decodes all PEM blocks present in `input` in order.
pub fn decode_all(input: String) -> Result<List<PemBlock>, String> {
    decode_all_acc(input, [])
}
