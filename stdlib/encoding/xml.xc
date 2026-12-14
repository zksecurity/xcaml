/// Standard library `std::encoding::xml` — Go `encoding/xml`-inspired
/// recursive-descent XML parser, DOM query helpers, and serializer in pure XCaml.
use std::html;
use std::list;
use std::string;

pub type XmlNode =
    | XmlText(String)
    | XmlElem(String, List<(String, String)>, List<XmlNode>);

// =========================================================================
// Query & serialization helpers
// =========================================================================

/// Serializes an `XmlNode` into well-formed XML text.
pub fn stringify(node: XmlNode) -> String {
    match node {
        XmlText(s) => html::escape_string(s),
        XmlElem(tag, attrs, children) => {
            let buf = rt::buf_new(64);
            rt::buf_push_char(buf, '<');
            rt::buf_push_str(buf, tag);
            list::for_each(attrs, (kv) => {
                let (k, v) = kv;
                rt::buf_push_char(buf, ' ');
                rt::buf_push_str(buf, k);
                rt::buf_push_str(buf, "=\"");
                rt::buf_push_str(buf, html::escape_string(v));
                rt::buf_push_char(buf, '"');
            });
            if list::is_empty(children) {
                rt::buf_push_str(buf, "/>");
            } else {
                rt::buf_push_char(buf, '>');
                list::for_each(children, (ch) => {
                    rt::buf_push_str(buf, stringify(ch));
                });
                rt::buf_push_str(buf, "</");
                rt::buf_push_str(buf, tag);
                rt::buf_push_char(buf, '>');
            }
            rt::buf_contents(buf)
        },
    }
}

fn collect_text(buf: rt::Buffer, node: XmlNode) -> Unit {
    match node {
        XmlText(s) => rt::buf_push_str(buf, s),
        XmlElem(_, _, children) =>
            list::for_each(children, (ch) => {
                collect_text(buf, ch);
            }),
    }
}

/// Concatenates all descendant text nodes inside `node`.
pub fn text_content(node: XmlNode) -> String {
    let buf = rt::buf_new(64);
    collect_text(buf, node);
    rt::buf_contents(buf)
}

/// Finds the first direct child element of `node` with tag name `tag`.
pub fn find_child(node: XmlNode, tag: String) -> Option<XmlNode> {
    match node {
        XmlElem(_, _, children) =>
            list::find(children, (ch) =>
                match ch {
                    XmlElem(t, _, _) => t == tag,
                    XmlText(_) => false,
                }
            ),
        XmlText(_) => None,
    }
}

/// Returns the value of attribute `name` on an `XmlElem`, if present.
pub fn attr(node: XmlNode, name: String) -> Option<String> {
    match node {
        XmlElem(_, attrs, _) =>
            match list::find(attrs, (kv) => {
                let (k, _) = kv;
                k == name
            }) {
                Some((_, v)) => Some(v),
                None => None,
            },
        XmlText(_) => None,
    }
}

// =========================================================================
// Recursive-descent XML parser
// =========================================================================

fn is_ws(c: Char) -> Bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

fn is_name_char(c: Char) -> Bool {
    let code = rt::char_code(c);
    (code >= 65 && code <= 90)
        || (code >= 97 && code <= 122)
        || (code >= 48 && code <= 57)
        || c == '_'
        || c == '-'
        || c == ':'
        || c == '.'
}

fn starts_at(src: String, pos: Int, pat: String) -> Bool {
    let plen = string::length(pat);
    if pos + plen > string::length(src) {
        false
    } else {
        rt::str_sub(src, pos, plen) == pat
    }
}

fn find_from(src: String, start: Int, needle: String) -> Option<Int> {
    let n = string::length(src);
    let m = string::length(needle);
    let mut i = start;
    let mut found = -1;
    while i + m <= n && found < 0 {
        if rt::str_sub(src, i, m) == needle {
            found = i;
        } else {
            i = i + 1;
        }
    }
    if found >= 0 { Some(found) } else { None }
}

fn skip_ws(src: String, pos: Int) -> Int {
    let n = string::length(src);
    let mut i = pos;
    while i < n && is_ws(rt::str_get(src, i)) {
        i = i + 1;
    }
    i
}

fn skip_misc(src: String, pos: Int) -> Result<Int, String> {
    let n = string::length(src);
    let mut i = skip_ws(src, pos);
    let mut go = true;
    let mut err_msg = "";
    while i < n && go && err_msg == "" {
        if starts_at(src, i, "<!--") {
            match find_from(src, i + 4, "-->") {
                Some(end_idx) => { i = skip_ws(src, end_idx + 3); },
                None => { err_msg = "unterminated XML comment"; },
            }
        } else if starts_at(src, i, "<?") {
            match find_from(src, i + 2, "?>") {
                Some(end_idx) => { i = skip_ws(src, end_idx + 2); },
                None => { err_msg = "unterminated XML processing instruction"; },
            }
        } else if starts_at(src, i, "<!DOCTYPE") || starts_at(src, i, "<!doctype") {
            match find_from(src, i + 9, ">") {
                Some(end_idx) => { i = skip_ws(src, end_idx + 1); },
                None => { err_msg = "unterminated XML DOCTYPE declaration"; },
            }
        } else {
            go = false;
        }
    }
    if err_msg != "" { Err(err_msg) } else { Ok(i) }
}

fn parse_name(src: String, pos: Int) -> Result<(String, Int), String> {
    let n = string::length(src);
    let mut i = pos;
    while i < n && is_name_char(rt::str_get(src, i)) {
        i = i + 1;
    }
    if i == pos {
        Err("expected XML name at offset " ++ int_to_string(pos))
    } else {
        Ok((rt::str_sub(src, pos, i - pos), i))
    }
}

fn parse_attr_value(src: String, pos: Int) -> Result<(String, Int), String> {
    let n = string::length(src);
    if pos >= n {
        Err("unexpected EOF reading XML attribute value")
    } else {
        let quote = rt::str_get(src, pos);
        if quote != '"' && quote != '\'' {
            Err("expected quoted XML attribute value at offset " ++ int_to_string(pos))
        } else {
            let mut i = pos + 1;
            while i < n && rt::str_get(src, i) != quote {
                i = i + 1;
            }
            if i >= n {
                Err("unterminated XML attribute value")
            } else {
                let raw = rt::str_sub(src, pos + 1, i - pos - 1);
                Ok((html::unescape_string(raw), i + 1))
            }
        }
    }
}

fn parse_attrs(
    src: String,
    pos: Int,
    acc: List<(String, String)>,
) -> Result<(List<(String, String)>, Bool, Int), String> {
    let n = string::length(src);
    let i = skip_ws(src, pos);
    if i >= n {
        Err("unterminated XML start tag")
    } else if starts_at(src, i, "/>") {
        Ok((list::rev(acc), true, i + 2))
    } else if rt::str_get(src, i) == '>' {
        Ok((list::rev(acc), false, i + 1))
    } else {
        match parse_name(src, i) {
            Err(e) => Err(e),
            Ok((aname, after_name)) => {
                let eq_pos = skip_ws(src, after_name);
                if eq_pos >= n || rt::str_get(src, eq_pos) != '=' {
                    Err("expected '=' after XML attribute '" ++ aname ++ "'")
                } else {
                    let val_pos = skip_ws(src, eq_pos + 1);
                    match parse_attr_value(src, val_pos) {
                        Err(e) => Err(e),
                        Ok((aval, after_val)) =>
                            parse_attrs(src, after_val, list::cons((aname, aval), acc)),
                    }
                }
            },
        }
    }
}

fn parse_children(
    src: String,
    pos: Int,
    tag: String,
    acc: List<XmlNode>,
) -> Result<(List<XmlNode>, Int), String> {
    let n = string::length(src);
    if pos >= n {
        Err("unclosed XML element <" ++ tag ++ ">")
    } else if starts_at(src, pos, "</") {
        let name_pos = skip_ws(src, pos + 2);
        match parse_name(src, name_pos) {
            Err(e) => Err(e),
            Ok((close_tag, after_name)) => {
                let gt_pos = skip_ws(src, after_name);
                if gt_pos >= n || rt::str_get(src, gt_pos) != '>' {
                    Err("expected '>' in XML closing tag </" ++ close_tag ++ ">")
                } else if close_tag != tag {
                    Err("mismatched XML closing tag: expected </" ++ tag ++ ">, got </" ++ close_tag ++ ">")
                } else {
                    Ok((list::rev(acc), gt_pos + 1))
                }
            },
        }
    } else if starts_at(src, pos, "<!--") {
        match find_from(src, pos + 4, "-->") {
            Some(end_idx) => parse_children(src, end_idx + 3, tag, acc),
            None => Err("unterminated XML comment"),
        }
    } else if starts_at(src, pos, "<![CDATA[") {
        match find_from(src, pos + 9, "]]>") {
            Some(end_idx) => {
                let raw = rt::str_sub(src, pos + 9, end_idx - pos - 9);
                parse_children(src, end_idx + 3, tag, list::cons(XmlText(raw), acc))
            },
            None => Err("unterminated XML CDATA section"),
        }
    } else if starts_at(src, pos, "<?") {
        match find_from(src, pos + 2, "?>") {
            Some(end_idx) => parse_children(src, end_idx + 2, tag, acc),
            None => Err("unterminated XML processing instruction"),
        }
    } else if rt::str_get(src, pos) == '<' {
        match parse_element(src, pos) {
            Err(e) => Err(e),
            Ok((child, next)) => parse_children(src, next, tag, list::cons(child, acc)),
        }
    } else {
        let mut i = pos;
        while i < n && rt::str_get(src, i) != '<' {
            i = i + 1;
        }
        let raw_text = rt::str_sub(src, pos, i - pos);
        let decoded = html::unescape_string(raw_text);
        parse_children(src, i, tag, list::cons(XmlText(decoded), acc))
    }
}

fn parse_element(src: String, pos: Int) -> Result<(XmlNode, Int), String> {
    let n = string::length(src);
    if pos >= n || rt::str_get(src, pos) != '<' {
        Err("expected '<' starting XML element at offset " ++ int_to_string(pos))
    } else {
        match parse_name(src, pos + 1) {
            Err(e) => Err(e),
            Ok((tag, after_name)) =>
                match parse_attrs(src, after_name, []) {
                    Err(e) => Err(e),
                    Ok((attrs, self_closing, next)) =>
                        if self_closing {
                            Ok((XmlElem(tag, attrs, []), next))
                        } else {
                            match parse_children(src, next, tag, []) {
                                Err(e) => Err(e),
                                Ok((children, after_close)) =>
                                    Ok((XmlElem(tag, attrs, children), after_close)),
                            }
                        },
                },
        }
    }
}

/// Parses an XML document into its root `XmlNode`.
pub fn parse(input: String) -> Result<XmlNode, String> {
    match skip_misc(input, 0) {
        Err(e) => Err(e),
        Ok(start) => {
            let n = string::length(input);
            if start >= n {
                Err("empty XML document")
            } else {
                match parse_element(input, start) {
                    Err(e) => Err(e),
                    Ok((root, after_root)) =>
                        match skip_misc(input, after_root) {
                            Err(e) => Err(e),
                            Ok(final_pos) =>
                                if final_pos == n {
                                    Ok(root)
                                } else {
                                    Err("trailing content after root XML element")
                                },
                        },
                }
            }
        },
    }
}
