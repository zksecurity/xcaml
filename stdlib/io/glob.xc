/// Standard library `std::io::glob` — Go `path/filepath.Match` & `Walk`
/// with globstar (`**`) recursive path matching in pure XCaml.

use std::collections::list;
use std::io::fs;
use std::io::path;
use std::text::string;

// =========================================================================
// Pattern Matching (`*`, `?`, `[abc]`, `[a-z]`, `[!a-z]`/`[^a-z]`, `\`, `**`)
// =========================================================================

/// Parses a `[...]` character class starting at `start` (pointing at `'['`)
/// and tests whether byte `ch` matches it.
/// Returns `Some((matched, next_pattern_index))` or `None` if malformed/unclosed.
fn parse_char_class(pat: String, plen: Int, start: Int, ch: Int) -> Option<(Bool, Int)> {
    let mut idx = start + 1;
    if idx >= plen {
        None
    } else {
        let mut negated = false;
        let first_c = rt::str_get(pat, idx);
        if first_c == '!' || first_c == '^' {
            negated = true;
            idx = idx + 1;
        }
        let content_start = idx;
        let mut matched = false;
        let mut closed = false;
        let mut bad = false;

        while idx < plen && !closed && !bad {
            let cur = rt::str_get(pat, idx);
            if cur == ']' && idx > content_start {
                closed = true;
                idx = idx + 1;
            } else {
                // Read lower bound or single literal character
                let mut lo = 0;
                if cur == '\\' {
                    idx = idx + 1;
                    if idx >= plen {
                        bad = true;
                    } else {
                        lo = rt::str_byte_at(pat, idx);
                        idx = idx + 1;
                    }
                } else {
                    lo = rt::str_byte_at(pat, idx);
                    idx = idx + 1;
                }

                if !bad {
                    // Check for range `lo-hi` (only when '-' is not immediately before ']')
                    if idx + 1 < plen && rt::str_get(pat, idx) == '-' && rt::str_get(pat, idx + 1) != ']' {
                        idx = idx + 1;
                        let mut hi = 0;
                        if rt::str_get(pat, idx) == '\\' {
                            idx = idx + 1;
                            if idx >= plen {
                                bad = true;
                            } else {
                                hi = rt::str_byte_at(pat, idx);
                                idx = idx + 1;
                            }
                        } else {
                            hi = rt::str_byte_at(pat, idx);
                            idx = idx + 1;
                        }
                        if !bad && lo <= hi && ch >= lo && ch <= hi {
                            matched = true;
                        }
                    } else {
                        if ch == lo {
                            matched = true;
                        }
                    }
                }
            }
        }

        if bad || !closed {
            None
        } else {
            let ok = if negated { !matched } else { matched };
            Some((ok, idx))
        }
    }
}

fn find_next_slash(text: String, tlen: Int, start: Int) -> Option<Int> {
    let mut k = start;
    let mut found = -1;
    while k < tlen && found < 0 {
        if rt::str_get(text, k) == '/' {
            found = k;
        }
        k = k + 1;
    }
    if found < 0 { None } else { Some(found) }
}

fn match_rec(
    pat: String,
    plen: Int,
    text: String,
    tlen: Int,
    memo: Array<Int>,
    pi: Int,
    ti: Int,
) -> Bool {
    let key = pi * (tlen + 1) + ti;
    let cached: Int = rt::arr_get(memo, key);
    if cached != 0 {
        cached == 2
    } else {
        let res = if pi == plen {
            ti == tlen
        } else if pi + 1 < plen && rt::str_get(pat, pi) == '*' && rt::str_get(pat, pi + 1) == '*' {
            // Collapse consecutive '*'s after '**'
            let mut end_stars = pi + 2;
            while end_stars < plen && rt::str_get(pat, end_stars) == '*' {
                end_stars = end_stars + 1;
            }
            let at_seg_start = pi == 0 || rt::str_get(pat, pi - 1) == '/';
            if at_seg_start && end_stars < plen && rt::str_get(pat, end_stars) == '/' {
                // `**/` matches zero or more whole directory segments
                if match_rec(pat, plen, text, tlen, memo, end_stars + 1, ti) {
                    true
                } else {
                    match find_next_slash(text, tlen, ti) {
                        None => false,
                        Some(slash_pos) => match_rec(pat, plen, text, tlen, memo, pi, slash_pos + 1),
                    }
                }
            } else {
                // `**` matches zero or more of any character including '/'
                match_rec(pat, plen, text, tlen, memo, end_stars, ti)
                    || (ti < tlen && match_rec(pat, plen, text, tlen, memo, pi, ti + 1))
            }
        } else if rt::str_get(pat, pi) == '*' {
            // `*` matches zero or more non-'/' characters
            match_rec(pat, plen, text, tlen, memo, pi + 1, ti)
                || (ti < tlen
                    && rt::str_get(text, ti) != '/'
                    && match_rec(pat, plen, text, tlen, memo, pi, ti + 1))
        } else if rt::str_get(pat, pi) == '?' {
            // `?` matches a single non-'/' character
            ti < tlen
                && rt::str_get(text, ti) != '/'
                && match_rec(pat, plen, text, tlen, memo, pi + 1, ti + 1)
        } else if rt::str_get(pat, pi) == '[' {
            if ti < tlen && rt::str_get(text, ti) != '/' {
                match parse_char_class(pat, plen, pi, rt::str_byte_at(text, ti)) {
                    None => false,
                    Some((ok, next_pi)) => ok && match_rec(pat, plen, text, tlen, memo, next_pi, ti + 1),
                }
            } else {
                false
            }
        } else if rt::str_get(pat, pi) == '\\' {
            if pi + 1 < plen
                && ti < tlen
                && rt::str_get(pat, pi + 1) == rt::str_get(text, ti)
            {
                match_rec(pat, plen, text, tlen, memo, pi + 2, ti + 1)
            } else {
                false
            }
        } else {
            ti < tlen
                && rt::str_get(pat, pi) == rt::str_get(text, ti)
                && match_rec(pat, plen, text, tlen, memo, pi + 1, ti + 1)
        };
        rt::arr_set(memo, key, if res { 2 } else { 1 });
        res
    }
}

/// Reports whether `text` matches the glob `pattern`.
/// Supports `*` (single segment), `?` (single non-`/` char), character classes
/// `[abc]`, `[a-z]`, `[!a-z]`/`[^a-z]`, `\` escaping, and `**` recursive
/// path matching.
pub fn match_pattern(pattern: String, text: String) -> Bool {
    let plen = rt::str_len(pattern);
    let tlen = rt::str_len(text);
    let memo = rt::arr_make((plen + 1) * (tlen + 1), 0);
    match_rec(pattern, plen, text, tlen, memo, 0, 0)
}

// =========================================================================
// Directory Walking & Globbing
// =========================================================================

fn walk_entries(dir: String, entries: List<String>, acc: List<String>) -> Result<List<String>, String> {
    match entries {
        [] => Ok(acc),
        [name, ..tl] => {
            let full = path::join(dir, name);
            if fs::is_dir(full) {
                match walk_dir_acc(full, acc) {
                    Err(e) => Err(e),
                    Ok(next_acc) => walk_entries(dir, tl, next_acc),
                }
            } else {
                walk_entries(dir, tl, list::cons(full, acc))
            }
        },
    }
}

fn walk_dir_acc(dir: String, acc: List<String>) -> Result<List<String>, String> {
    match fs::list_dir(dir) {
        Err(e) => Err(e),
        Ok(entries) => walk_entries(dir, entries, acc),
    }
}

/// Recursively walks `root` and returns all file paths in lexicographically sorted order.
pub fn walk(root: String) -> Result<List<String>, String> {
    if !fs::exists(root) {
        Err("glob::walk: path does not exist: " ++ root)
    } else if !fs::is_dir(root) {
        Ok([root])
    } else {
        match walk_dir_acc(root, []) {
            Err(e) => Err(e),
            Ok(files) => Ok(rt::list_sort(files, (a, b) => rt::str_compare(a, b))),
        }
    }
}

fn strip_trailing_slashes(p: String) -> String {
    let n = rt::str_len(p);
    if n <= 1 {
        p
    } else if string::ends_with(p, "/") {
        strip_trailing_slashes(rt::str_sub(p, 0, n - 1))
    } else {
        p
    }
}

fn relative_to(root: String, full_path: String) -> String {
    let clean_root = strip_trailing_slashes(root);
    let prefix = if clean_root == "/" { "/" } else { clean_root ++ "/" };
    if string::starts_with(full_path, prefix) {
        let plen = rt::str_len(prefix);
        rt::str_sub(full_path, plen, rt::str_len(full_path) - plen)
    } else {
        full_path
    }
}

/// Walks `root` and returns sorted file paths whose relative path (from `root`)
/// or basename matches `pattern`.
pub fn glob_dir(root: String, pattern: String) -> Result<List<String>, String> {
    match walk(root) {
        Err(e) => Err(e),
        Ok(files) => Ok(list::filter(files, (f) => {
            let rel = relative_to(root, f);
            let base = path::basename(f);
            match_pattern(pattern, rel) || match_pattern(pattern, base)
        })),
    }
}
