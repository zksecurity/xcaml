// std::regex — Pure-XCaml Regular Expression Engine (Go `regexp`)
// Supports: literals, `.`, `^`, `$`, `*`, `+`, `?`, `[abc]`, `[^abc]`, `[a-z]`,
// character escapes `\d`, `\D`, `\w`, `\W`, `\s`, `\S`, `\|`, and `(...)` grouping.

use std::list;

pub type RegexMatch = {
    start: Int,
    end: Int,
    text: String,
};

type ClassItem =
    | Single(Char)
    | Range(Char, Char);

type ReNode =
    | Empty
    | Lit(Char)
    | Any
    | AnchorStart
    | AnchorEnd
    | CharClass(Bool, List<ClassItem>)
    | EscClass(Char)
    | Seq(List<ReNode>)
    | Alt(ReNode, ReNode)
    | Star(ReNode)
    | Plus(ReNode)
    | Opt(ReNode);

pub type Regex = {
    source: String,
    ast: ReNode,
};

type ParseState = {
    src: String,
    len: Int,
    mut pos: Int,
};

fn p_peek(st: ParseState) -> Option<Char> {
    if st.pos < st.len { Some(rt::str_get(st.src, st.pos)) } else { None }
}

fn p_next(st: ParseState) -> Option<Char> {
    if st.pos < st.len {
        let c = rt::str_get(st.src, st.pos);
        st.pos = st.pos + 1;
        Some(c)
    } else {
        None
    }
}

fn parse_alt(st: ParseState) -> Result<ReNode, String> {
    match parse_seq(st) {
        Err(e) => Err(e),
        Ok(left) => match p_peek(st) {
            Some('|') => {
                let _ = p_next(st);
                match parse_alt(st) {
                    Ok(right) => Ok(Alt(left, right)),
                    Err(e) => Err(e),
                }
            },
            _ => Ok(left),
        },
    }
}

fn parse_seq(st: ParseState) -> Result<ReNode, String> {
    parse_seq_acc(st, [])
}

fn parse_seq_acc(st: ParseState, acc: List<ReNode>) -> Result<ReNode, String> {
    match p_peek(st) {
        None => Ok(simplify_seq(list::rev(acc))),
        Some('|') => Ok(simplify_seq(list::rev(acc))),
        Some(')') => Ok(simplify_seq(list::rev(acc))),
        Some(_) => match parse_quant(st) {
            Ok(node) => parse_seq_acc(st, rt::list_cons(node, acc)),
            Err(e) => Err(e),
        },
    }
}

fn simplify_seq(nodes: List<ReNode>) -> ReNode {
    match nodes {
        [] => Empty,
        [single] => single,
        many => Seq(many),
    }
}

fn parse_quant(st: ParseState) -> Result<ReNode, String> {
    match parse_atom(st) {
        Err(e) => Err(e),
        Ok(atom) => match p_peek(st) {
            Some('*') => { let _ = p_next(st); Ok(Star(atom)) },
            Some('+') => { let _ = p_next(st); Ok(Plus(atom)) },
            Some('?') => { let _ = p_next(st); Ok(Opt(atom)) },
            _ => Ok(atom),
        },
    }
}

fn parse_atom(st: ParseState) -> Result<ReNode, String> {
    match p_next(st) {
        None => Err("unexpected end of regex"),
        Some('.') => Ok(Any),
        Some('^') => Ok(AnchorStart),
        Some('$') => Ok(AnchorEnd),
        Some('(') => {
            match parse_alt(st) {
                Err(e) => Err(e),
                Ok(inner) => match p_next(st) {
                    Some(')') => Ok(inner),
                    _ => Err("unclosed '(' in regex"),
                },
            }
        },
        Some('[') => parse_char_class(st),
        Some('\\') => match p_next(st) {
            None => Err("trailing backslash in regex"),
            Some('d') => Ok(EscClass('d')),
            Some('D') => Ok(EscClass('D')),
            Some('w') => Ok(EscClass('w')),
            Some('W') => Ok(EscClass('W')),
            Some('s') => Ok(EscClass('s')),
            Some('S') => Ok(EscClass('S')),
            Some('n') => Ok(Lit('\n')),
            Some('t') => Ok(Lit('\t')),
            Some('r') => Ok(Lit('\r')),
            Some(c) => Ok(Lit(c)),
        },
        Some('*') => Err("unexpected '*' quantifier"),
        Some('+') => Err("unexpected '+' quantifier"),
        Some('?') => Err("unexpected '?' quantifier"),
        Some(c) => Ok(Lit(c)),
    }
}

fn parse_char_class(st: ParseState) -> Result<ReNode, String> {
    let negated = match p_peek(st) {
        Some('^') => { let _ = p_next(st); true },
        _ => false,
    };
    let mut items: List<ClassItem> = [];
    let mut closed = false;
    while st.pos < st.len && !closed {
        match p_next(st) {
            None => (),
            Some(']') => { closed = true; },
            Some(c1) => {
                let first = if c1 == '\\' {
                    match p_next(st) { Some(esc) => esc, None => '\\' }
                } else { c1 };
                if st.pos + 1 < st.len && rt::str_get(st.src, st.pos) == '-' && rt::str_get(st.src, st.pos + 1) != ']' {
                    let _ = p_next(st); // consume '-'
                    match p_next(st) {
                        Some(c2) => {
                            items = rt::list_cons(Range(first, c2), items);
                        },
                        None => (),
                    }
                } else {
                    items = rt::list_cons(Single(first), items);
                }
            },
        }
    }
    if !closed { Err("unclosed '[' character class in regex") }
    else { Ok(CharClass(negated, list::rev(items))) }
}

/// Compile a regular expression pattern (Go `regexp.Compile`).
pub fn compile(pattern: String) -> Result<Regex, String> {
    let st = { src: pattern, len: rt::str_len(pattern), pos: 0 };
    match parse_alt(st) {
        Err(e) => Err(e),
        Ok(ast) => {
            if st.pos < st.len { Err("unexpected trailing ')' in regex") }
            else { Ok({ source: pattern, ast: ast }) }
        },
    }
}

fn is_digit(c: Char) -> Bool {
    let code = rt::char_code(c);
    code >= 48 && code <= 57
}

fn is_word(c: Char) -> Bool {
    let code = rt::char_code(c);
    (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || (code >= 48 && code <= 57) || c == '_'
}

fn is_space(c: Char) -> Bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

fn match_esc_class(kind: Char, c: Char) -> Bool {
    match kind {
        'd' => is_digit(c),
        'D' => !is_digit(c),
        'w' => is_word(c),
        'W' => !is_word(c),
        's' => is_space(c),
        'S' => !is_space(c),
        _ => false,
    }
}

fn match_class_items(items: List<ClassItem>, c: Char) -> Bool {
    let code = rt::char_code(c);
    match items {
        [] => false,
        [Single(x), ...rest] => if c == x { true } else { match_class_items(rest, c) },
        [Range(lo, hi), ...rest] => {
            if code >= rt::char_code(lo) && code <= rt::char_code(hi) { true }
            else { match_class_items(rest, c) }
        },
    }
}

// Continuation-passing matcher returning all reachable end positions (ordered greedy-first).
fn eval_node(node: ReNode, text: String, len: Int, pos: Int, cont: fn(Int) -> Option<Int>) -> Option<Int> {
    match node {
        Empty => cont(pos),
        AnchorStart => if pos == 0 { cont(pos) } else { None },
        AnchorEnd => if pos == len { cont(pos) } else { None },
        Lit(ch) => {
            if pos < len && rt::str_get(text, pos) == ch { cont(pos + 1) } else { None }
        },
        Any => {
            if pos < len && rt::str_get(text, pos) != '\n' { cont(pos + 1) } else { None }
        },
        EscClass(kind) => {
            if pos < len && match_esc_class(kind, rt::str_get(text, pos)) { cont(pos + 1) } else { None }
        },
        CharClass(neg, items) => {
            if pos < len {
                let hit = match_class_items(items, rt::str_get(text, pos));
                let ok = if neg { !hit } else { hit };
                if ok { cont(pos + 1) } else { None }
            } else { None }
        },
        Seq(nodes) => eval_seq(nodes, text, len, pos, cont),
        Alt(a, b) => match eval_node(a, text, len, pos, cont) {
            Some(end_pos) => Some(end_pos),
            None => eval_node(b, text, len, pos, cont),
        },
        Opt(inner) => match eval_node(inner, text, len, pos, cont) {
            Some(end_pos) => Some(end_pos),
            None => cont(pos),
        },
        Star(inner) => eval_star(inner, text, len, pos, cont),
        Plus(inner) => eval_node(inner, text, len, pos, (next_pos) => eval_star(inner, text, len, next_pos, cont)),
    }
}

fn eval_seq(nodes: List<ReNode>, text: String, len: Int, pos: Int, cont: fn(Int) -> Option<Int>) -> Option<Int> {
    match nodes {
        [] => cont(pos),
        [head, ...tail] => eval_node(head, text, len, pos, (next_pos) => eval_seq(tail, text, len, next_pos, cont)),
    }
}

fn eval_star(inner: ReNode, text: String, len: Int, pos: Int, cont: fn(Int) -> Option<Int>) -> Option<Int> {
    // Greedy: try matching one more repetition (requiring progress to avoid infinite loops), else backtrack
    let greedy = eval_node(inner, text, len, pos, (next_pos) => {
        if next_pos > pos { eval_star(inner, text, len, next_pos, cont) }
        else { None }
    });
    match greedy {
        Some(end_pos) => Some(end_pos),
        None => cont(pos),
    }
}

fn find_from(re: Regex, text: String, start_at: Int) -> Option<RegexMatch> {
    let len = rt::str_len(text);
    let mut pos = start_at;
    let mut found: Option<RegexMatch> = None;
    while pos <= len && match found { None => true, Some(_) => false } {
        match eval_node(re.ast, text, len, pos, (end_pos) => Some(end_pos)) {
            Some(end_pos) => {
                found = Some({
                    start: pos,
                    end: end_pos,
                    text: rt::str_sub(text, pos, end_pos - pos),
                });
            },
            None => {
                pos = pos + 1;
            },
        }
    }
    found
}

/// Find the leftmost match of `re` in `text` (Go `(*Regexp).FindString`).
pub fn find(re: Regex, text: String) -> Option<RegexMatch> {
    find_from(re, text, 0)
}

/// Test whether `re` matches anywhere in `text` (Go `(*Regexp).MatchString`).
pub fn is_match(re: Regex, text: String) -> Bool {
    match find(re, text) {
        Some(_) => true,
        None => false,
    }
}

/// Find all non-overlapping matches of `re` in `text` (Go `(*Regexp).FindAllString`).
pub fn find_all(re: Regex, text: String) -> List<RegexMatch> {
    let len = rt::str_len(text);
    let mut pos = 0;
    let mut acc: List<RegexMatch> = [];
    let mut done = false;
    while !done && pos <= len {
        match find_from(re, text, pos) {
            None => { done = true; },
            Some(m) => {
                acc = rt::list_cons(m, acc);
                if m.end > pos {
                    pos = m.end;
                } else {
                    pos = m.end + 1;
                }
            },
        }
    }
    list::rev(acc)
}

/// Replace all non-overlapping matches of `re` with `replacement` (Go `(*Regexp).ReplaceAllString`).
pub fn replace_all(re: Regex, text: String, replacement: String) -> String {
    let matches = find_all(re, text);
    let buf = rt::buf_new(rt::str_len(text));
    let mut cursor = 0;
    list::for_each(matches, (m) => {
        if m.start > cursor {
            rt::buf_push_str(buf, rt::str_sub(text, cursor, m.start - cursor));
        }
        rt::buf_push_str(buf, replacement);
        cursor = m.end;
    });
    let len = rt::str_len(text);
    if cursor < len {
        rt::buf_push_str(buf, rt::str_sub(text, cursor, len - cursor));
    }
    rt::buf_contents(buf)
}

/// Split `text` around matches of `re` (Go `(*Regexp).Split`).
pub fn split(re: Regex, text: String) -> List<String> {
    let matches = find_all(re, text);
    let mut parts: List<String> = [];
    let mut cursor = 0;
    list::for_each(matches, (m) => {
        parts = rt::list_cons(rt::str_sub(text, cursor, m.start - cursor), parts);
        cursor = m.end;
    });
    let len = rt::str_len(text);
    parts = rt::list_cons(rt::str_sub(text, cursor, len - cursor), parts);
    list::rev(parts)
}
