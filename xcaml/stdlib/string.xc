/// Standard library `std::string` — batteries-included string utilities in XCaml.

pub fn length(s: String) -> Int { rt::str_len(s) }
pub fn is_empty(s: String) -> Bool { length(s) == 0 }
pub fn trim(s: String) -> String { rt::str_trim(s) }
pub fn to_upper(s: String) -> String { rt::str_upper(s) }
pub fn to_lower(s: String) -> String { rt::str_lower(s) }
pub fn concat(a: String, b: String) -> String { a ++ b }
pub fn join(sep: String, items: List<String>) -> String { rt::str_join(sep, items) }
pub fn split(s: String, sep: Char) -> List<String> { rt::str_split_char(s, sep) }
pub fn lines(s: String) -> List<String> { split(s, '\n') }
pub fn from_int(n: Int) -> String { int_to_string(n) }
pub fn to_int(s: String) -> Option<Int> { rt::parse_int(trim(s)) }
pub fn to_float(s: String) -> Option<Float> { rt::parse_float(trim(s)) }

pub fn slice(s: String, start: Int, len: Int) -> Option<String> {
    if start < 0 || len < 0 || start + len > length(s) {
        None
    } else {
        Some(rt::str_sub(s, start, len))
    }
}

pub fn starts_with(s: String, prefix: String) -> Bool {
    let plen = length(prefix);
    if plen > length(s) {
        false
    } else {
        rt::str_sub(s, 0, plen) == prefix
    }
}

pub fn ends_with(s: String, suffix: String) -> Bool {
    let slen = length(s);
    let suflen = length(suffix);
    if suflen > slen {
        false
    } else {
        rt::str_sub(s, slen - suflen, suflen) == suffix
    }
}

fn index_of_from(haystack: String, needle: String, start: Int) -> Option<Int> {
    let hlen = length(haystack);
    let nlen = length(needle);
    if nlen == 0 {
        Some(start)
    } else if start + nlen > hlen {
        None
    } else if rt::str_sub(haystack, start, nlen) == needle {
        Some(start)
    } else {
        index_of_from(haystack, needle, start + 1)
    }
}

pub fn index_of(haystack: String, needle: String) -> Option<Int> {
    index_of_from(haystack, needle, 0)
}

pub fn contains(haystack: String, needle: String) -> Bool {
    match index_of(haystack, needle) {
        Some(_) => true,
        None => false,
    }
}

pub fn replace(s: String, from: String, to: String) -> String {
    let flen = length(from);
    if flen == 0 {
        s
    } else {
        let buf = rt::buf_new(length(s));
        let slen = length(s);
        let mut i = 0;
        while i < slen {
            if i + flen <= slen && rt::str_sub(s, i, flen) == from {
                rt::buf_push_str(buf, to);
                i = i + flen;
            } else {
                rt::buf_push_char(buf, rt::str_get(s, i));
                i = i + 1;
            }
        }
        rt::buf_contents(buf)
    }
}

pub fn repeat(s: String, count: Int) -> String {
    if count <= 0 {
        ""
    } else {
        let buf = rt::buf_new(length(s) * count);
        let mut i = 0;
        while i < count {
            rt::buf_push_str(buf, s);
            i = i + 1;
        }
        rt::buf_contents(buf)
    }
}

pub fn pad_left(s: String, width: Int, pad_char: Char) -> String {
    let diff = width - length(s);
    if diff <= 0 { s } else { rt::str_make(diff, pad_char) ++ s }
}

pub fn pad_right(s: String, width: Int, pad_char: Char) -> String {
    let diff = width - length(s);
    if diff <= 0 { s } else { s ++ rt::str_make(diff, pad_char) }
}
