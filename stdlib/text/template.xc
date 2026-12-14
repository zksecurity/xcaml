/// Standard library `std::template` — Go `text/template` and `html/template`-inspired
/// template engine written in pure XCaml.
use std::html;
use std::list;
use std::string;

/// Dynamic data value passed into template rendering contexts.
pub type Value =
    | TNull
    | TBool(Bool)
    | TInt(Int)
    | TStr(String)
    | TList(List<Value>)
    | TMap(List<(String, Value)>);

type Token =
    | TokText(String)
    | TokPrint(String)
    | TokRaw(String)
    | TokIf(String)
    | TokElseIf(String)
    | TokElse
    | TokRange(String)
    | TokEnd;

type Node =
    | NText(String)
    | NPrint(String, Bool)
    | NIf(String, List<Node>, List<Node>)
    | NRange(String, List<Node>, List<Node>);

fn is_ws(c: Char) -> Bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

fn trim_right_ws(s: String) -> String {
    let mut end_idx = rt::str_len(s);
    while end_idx > 0 && is_ws(rt::str_get(s, end_idx - 1)) {
        end_idx = end_idx - 1;
    }
    rt::str_sub(s, 0, end_idx)
}

fn trim_left_ws(s: String) -> String {
    let n = rt::str_len(s);
    let mut start = 0;
    while start < n && is_ws(rt::str_get(s, start)) {
        start = start + 1;
    }
    rt::str_sub(s, start, n - start)
}

/// Splits a trimmed action string into `(first_word, trimmed_rest)`.
fn split_keyword(s: String) -> (String, String) {
    let n = rt::str_len(s);
    let mut i = 0;
    while i < n && !is_ws(rt::str_get(s, i)) {
        i = i + 1;
    }
    let kw = rt::str_sub(s, 0, i);
    let rest = if i < n { string::trim(rt::str_sub(s, i, n - i)) } else { "" };
    (kw, rest)
}

/// Finds the byte index of a 2-character ASCII sequence `(c0, c1)` starting at `from`.
/// Returns `-1` if not found.
fn find_pair(s: String, from: Int, c0: Char, c1: Char) -> Int {
    let n = rt::str_len(s);
    let mut i = from;
    let mut found = -1;
    while i + 1 < n && found < 0 {
        if rt::str_get(s, i) == c0 && rt::str_get(s, i + 1) == c1 {
            found = i;
        } else {
            i = i + 1;
        }
    }
    found
}

fn parse_action_token(raw_inner: String) -> Result<Option<Token>, String> {
    let trimmed = string::trim(raw_inner);
    if string::is_empty(trimmed) {
        Err("empty template action {{ }}")
    } else {
        let (kw, rest) = split_keyword(trimmed);
        match kw {
            "end" =>
                if string::is_empty(rest) {
                    Ok(Some(TokEnd))
                } else {
                    Err("unexpected arguments after {{ end }}: " ++ rest)
                },
            "else" =>
                if string::is_empty(rest) {
                    Ok(Some(TokElse))
                } else {
                    let (kw2, rest2) = split_keyword(rest);
                    if kw2 == "if" && !string::is_empty(rest2) {
                        Ok(Some(TokElseIf(rest2)))
                    } else {
                        Err("invalid {{ else }} directive: " ++ rest)
                    }
                },
            "if" =>
                if string::is_empty(rest) {
                    Err("missing condition in {{ if }}")
                } else {
                    Ok(Some(TokIf(rest)))
                },
            "range" =>
                if string::is_empty(rest) {
                    Err("missing expression in {{ range }}")
                } else {
                    Ok(Some(TokRange(rest)))
                },
            "raw" =>
                if string::is_empty(rest) {
                    Err("missing expression in {{ raw }}")
                } else {
                    Ok(Some(TokRaw(rest)))
                },
            _ => Ok(Some(TokPrint(trimmed))),
        }
    }
}

fn tokenize(tmpl: String) -> Result<List<Token>, String> {
    let n = rt::str_len(tmpl);
    let mut i = 0;
    let mut acc: List<Token> = [];
    let mut trim_next_text = false;
    let mut err_msg = "";

    while i < n && err_msg == "" {
        let open_pos = find_pair(tmpl, i, '{', '{');
        if open_pos < 0 {
            let tail = rt::str_sub(tmpl, i, n - i);
            let txt = if trim_next_text { trim_left_ws(tail) } else { tail };
            if !string::is_empty(txt) {
                acc = list::cons(TokText(txt), acc);
            }
            i = n;
        } else {
            // Check for optional `{{-` left-trim marker (must be followed by whitespace or comment/end).
            let has_left_trim = open_pos + 2 < n && rt::str_get(tmpl, open_pos + 2) == '-'
                && (open_pos + 3 < n && is_ws(rt::str_get(tmpl, open_pos + 3)));
            let action_start = if has_left_trim { open_pos + 3 } else { open_pos + 2 };

            if open_pos > i {
                let raw_txt = rt::str_sub(tmpl, i, open_pos - i);
                let txt1 = if trim_next_text { trim_left_ws(raw_txt) } else { raw_txt };
                let txt2 = if has_left_trim { trim_right_ws(txt1) } else { txt1 };
                if !string::is_empty(txt2) {
                    acc = list::cons(TokText(txt2), acc);
                }
            }
            trim_next_text = false;

            // Skip whitespace inside action to check for `/* comment */`.
            let mut k = action_start;
            while k < n && is_ws(rt::str_get(tmpl, k)) {
                k = k + 1;
            }
            if k + 1 < n && rt::str_get(tmpl, k) == '/' && rt::str_get(tmpl, k + 1) == '*' {
                let close_comment = find_pair(tmpl, k + 2, '*', '/');
                if close_comment < 0 {
                    err_msg = "unclosed template comment {{ /* ... */ }}";
                } else {
                    let mut after = close_comment + 2;
                    while after < n && is_ws(rt::str_get(tmpl, after)) {
                        after = after + 1;
                    }
                    let has_right_trim = after < n && rt::str_get(tmpl, after) == '-';
                    let close_pos = if has_right_trim { after + 1 } else { after };
                    if close_pos + 1 < n && rt::str_get(tmpl, close_pos) == '}' && rt::str_get(tmpl, close_pos + 1) == '}' {
                        trim_next_text = has_right_trim;
                        i = close_pos + 2;
                    } else {
                        err_msg = "expected '}}' after template comment '*/'";
                    }
                }
            } else {
                let close_pos = find_pair(tmpl, action_start, '}', '}');
                if close_pos < 0 {
                    err_msg = "unclosed template action '{{'";
                } else {
                    let has_right_trim = close_pos > action_start
                        && rt::str_get(tmpl, close_pos - 1) == '-'
                        && close_pos - 1 > action_start
                        && is_ws(rt::str_get(tmpl, close_pos - 2));
                    let inner_end = if has_right_trim { close_pos - 1 } else { close_pos };
                    let inner = rt::str_sub(tmpl, action_start, inner_end - action_start);
                    match parse_action_token(inner) {
                        Ok(Some(tok)) => {
                            acc = list::cons(tok, acc);
                            trim_next_text = has_right_trim;
                            i = close_pos + 2;
                        },
                        Ok(None) => {
                            trim_next_text = has_right_trim;
                            i = close_pos + 2;
                        },
                        Err(msg) => {
                            err_msg = msg;
                        },
                    }
                }
            }
        }
    }

    if err_msg != "" {
        Err(err_msg)
    } else {
        Ok(list::rev(acc))
    }
}

fn parse_if_node(cond: String, toks: List<Token>) -> Result<(Node, List<Token>), String> {
    match parse_block(toks) {
        Err(msg) => Err(msg),
        Ok((then_nodes, term, rem)) =>
            match term {
                None => Err("unclosed {{ if }}: missing {{ end }}"),
                Some(TokEnd) => Ok((NIf(cond, then_nodes, []), rem)),
                Some(TokElse) =>
                    match parse_block(rem) {
                        Err(msg) => Err(msg),
                        Ok((else_nodes, term2, rem2)) =>
                            match term2 {
                                Some(TokEnd) => Ok((NIf(cond, then_nodes, else_nodes), rem2)),
                                None => Err("unclosed {{ else }}: missing {{ end }}"),
                                Some(_) => Err("unexpected {{ else }} after {{ else }}"),
                            },
                    },
                Some(TokElseIf(cond2)) =>
                    match parse_if_node(cond2, rem) {
                        Err(msg) => Err(msg),
                        Ok((elif_node, rem2)) => Ok((NIf(cond, then_nodes, [elif_node]), rem2)),
                    },
                Some(_) => Err("internal parser error in {{ if }}"),
            },
    }
}

fn parse_range_node(expr: String, toks: List<Token>) -> Result<(Node, List<Token>), String> {
    match parse_block(toks) {
        Err(msg) => Err(msg),
        Ok((body_nodes, term, rem)) =>
            match term {
                None => Err("unclosed {{ range }}: missing {{ end }}"),
                Some(TokEnd) => Ok((NRange(expr, body_nodes, []), rem)),
                Some(TokElse) =>
                    match parse_block(rem) {
                        Err(msg) => Err(msg),
                        Ok((else_nodes, term2, rem2)) =>
                            match term2 {
                                Some(TokEnd) => Ok((NRange(expr, body_nodes, else_nodes), rem2)),
                                None => Err("unclosed {{ range }} {{ else }}: missing {{ end }}"),
                                Some(_) => Err("unexpected {{ else }} in {{ range }}"),
                            },
                    },
                Some(TokElseIf(_)) => Err("unexpected {{ else if }} inside {{ range }}"),
                Some(_) => Err("internal parser error in {{ range }}"),
            },
    }
}

fn parse_block_acc(
    toks: List<Token>,
    acc: List<Node>,
) -> Result<(List<Node>, Option<Token>, List<Token>), String> {
    match toks {
        [] => Ok((list::rev(acc), None, [])),
        [tok, ..rest] =>
            match tok {
                TokEnd => Ok((list::rev(acc), Some(TokEnd), rest)),
                TokElse => Ok((list::rev(acc), Some(TokElse), rest)),
                TokElseIf(c) => Ok((list::rev(acc), Some(TokElseIf(c)), rest)),
                TokText(s) => parse_block_acc(rest, list::cons(NText(s), acc)),
                TokPrint(expr) => parse_block_acc(rest, list::cons(NPrint(expr, false), acc)),
                TokRaw(expr) => parse_block_acc(rest, list::cons(NPrint(expr, true), acc)),
                TokIf(cond) =>
                    match parse_if_node(cond, rest) {
                        Err(msg) => Err(msg),
                        Ok((node, rem)) => parse_block_acc(rem, list::cons(node, acc)),
                    },
                TokRange(expr) =>
                    match parse_range_node(expr, rest) {
                        Err(msg) => Err(msg),
                        Ok((node, rem)) => parse_block_acc(rem, list::cons(node, acc)),
                    },
            },
    }
}

fn parse_block(toks: List<Token>) -> Result<(List<Node>, Option<Token>, List<Token>), String> {
    parse_block_acc(toks, [])
}

fn parse(tmpl: String) -> Result<List<Node>, String> {
    match tokenize(tmpl) {
        Err(msg) => Err(msg),
        Ok(toks) =>
            match parse_block(toks) {
                Err(msg) => Err(msg),
                Ok((nodes, None, _)) => Ok(nodes),
                Ok((_, Some(TokEnd), _)) => Err("unexpected {{ end }} without matching block"),
                Ok((_, Some(TokElse), _)) => Err("unexpected {{ else }} outside {{ if }}/{{ range }}"),
                Ok((_, Some(TokElseIf(_)), _)) => Err("unexpected {{ else if }} outside {{ if }}"),
                Ok((_, Some(_), _)) => Err("unexpected closing directive"),
            },
    }
}

fn lookup_field(val: Value, key: String) -> Value {
    match val {
        TMap(kvs) =>
            match list::find(kvs, (kv) => {
                let (k, _) = kv;
                k == key
            }) {
                Some((_, v)) => v,
                None => TNull,
            },
        _ => TNull,
    }
}

fn lookup_path(val: Value, segs: List<String>) -> Result<Value, String> {
    match segs {
        [] => Ok(val),
        [seg, ..rest] =>
            if string::is_empty(seg) {
                Err("empty segment in template field path")
            } else {
                lookup_path(lookup_field(val, seg), rest)
            },
    }
}

fn is_truthy(val: Value) -> Bool {
    match val {
        TNull => false,
        TBool(b) => b,
        TInt(n) => n != 0,
        TStr(s) => rt::str_len(s) > 0,
        TList(xs) => !list::is_empty(xs),
        TMap(kvs) => !list::is_empty(kvs),
    }
}

fn eval_expr(expr: String, ctx: Value) -> Result<Value, String> {
    let e = string::trim(expr);
    if e == "." {
        Ok(ctx)
    } else if e == "true" {
        Ok(TBool(true))
    } else if e == "false" {
        Ok(TBool(false))
    } else if string::starts_with(e, ".") {
        let rest = rt::str_sub(e, 1, rt::str_len(e) - 1);
        let segs = string::split(rest, '.');
        lookup_path(ctx, segs)
    } else {
        let (kw, rest) = split_keyword(e);
        if kw == "not" && !string::is_empty(rest) {
            match eval_expr(rest, ctx) {
                Ok(v) => Ok(TBool(!is_truthy(v))),
                Err(msg) => Err(msg),
            }
        } else {
            Err("invalid template expression: " ++ e)
        }
    }
}

fn value_to_string(val: Value) -> String {
    match val {
        TNull => "",
        TBool(true) => "true",
        TBool(false) => "false",
        TInt(n) => int_to_string(n),
        TStr(s) => s,
        TList(xs) => "[" ++ string::join(", ", list::map(xs, value_to_string)) ++ "]",
        TMap(kvs) => {
            let parts = list::map(kvs, (kv) => {
                let (k, v) = kv;
                k ++ ": " ++ value_to_string(v)
            });
            "{" ++ string::join(", ", parts) ++ "}"
        },
    }
}

fn eval_nodes(
    nodes: List<Node>,
    ctx: Value,
    escape_html: Bool,
    buf: rt::Buffer,
) -> Result<Unit, String> {
    match nodes {
        [] => Ok(()),
        [node, ..rest] => {
            let step = match node {
                NText(s) => {
                    rt::buf_push_str(buf, s);
                    Ok(())
                },
                NPrint(expr, is_raw) =>
                    match eval_expr(expr, ctx) {
                        Err(msg) => Err(msg),
                        Ok(v) => {
                            let s = value_to_string(v);
                            let out = if escape_html && !is_raw {
                                html::escape_string(s)
                            } else {
                                s
                            };
                            rt::buf_push_str(buf, out);
                            Ok(())
                        },
                    },
                NIf(cond, then_nodes, else_nodes) =>
                    match eval_expr(cond, ctx) {
                        Err(msg) => Err(msg),
                        Ok(v) =>
                            if is_truthy(v) {
                                eval_nodes(then_nodes, ctx, escape_html, buf)
                            } else {
                                eval_nodes(else_nodes, ctx, escape_html, buf)
                            },
                    },
                NRange(expr, body_nodes, else_nodes) =>
                    match eval_expr(expr, ctx) {
                        Err(msg) => Err(msg),
                        Ok(TNull) => eval_nodes(else_nodes, ctx, escape_html, buf),
                        Ok(TList([])) => eval_nodes(else_nodes, ctx, escape_html, buf),
                        Ok(TList(items)) => eval_range_items(items, body_nodes, escape_html, buf),
                        Ok(_) => Err("{{ range }} requires a TList value"),
                    },
            };
            match step {
                Err(msg) => Err(msg),
                Ok(()) => eval_nodes(rest, ctx, escape_html, buf),
            }
        },
    }
}

fn eval_range_items(
    items: List<Value>,
    body_nodes: List<Node>,
    escape_html: Bool,
    buf: rt::Buffer,
) -> Result<Unit, String> {
    match items {
        [] => Ok(()),
        [item, ..rest] =>
            match eval_nodes(body_nodes, item, escape_html, buf) {
                Err(msg) => Err(msg),
                Ok(()) => eval_range_items(rest, body_nodes, escape_html, buf),
            },
    }
}

fn render_impl(tmpl: String, ctx: Value, escape_html: Bool) -> Result<String, String> {
    match parse(tmpl) {
        Err(msg) => Err(msg),
        Ok(nodes) => {
            let buf = rt::buf_new(rt::str_len(tmpl));
            match eval_nodes(nodes, ctx, escape_html, buf) {
                Err(msg) => Err(msg),
                Ok(()) => Ok(rt::buf_contents(buf)),
            }
        },
    }
}

/// Renders a template in plain-text mode (like Go's `text/template`).
pub fn render(tmpl: String, ctx: Value) -> Result<String, String> {
    render_impl(tmpl, ctx, false)
}

/// Renders a template in HTML auto-escaping mode (like Go's `html/template`).
/// Interpolated values are escaped via `html::escape_string` except inside `{{ raw ... }}`.
pub fn render_html(tmpl: String, ctx: Value) -> Result<String, String> {
    render_impl(tmpl, ctx, true)
}
