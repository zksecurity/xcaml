/// Standard library `std::bufio` (`std::io::bufio`) — Buffered streaming I/O
/// and scanners inspired by Rust `std::io::{BufReader, BufWriter}` and Go `bufio`.

pub type BufReader = {
    data: String,
    len: Int,
    mut pos: Int,
};

pub type BufWriter = {
    buf: rt::Buffer,
    mut written: Int,
};

fn rev_acc<T>(acc: List<T>, xs: List<T>) -> List<T> {
    match xs {
        [] => acc,
        [x, ..tl] => rev_acc(rt::list_cons(x, acc), tl),
    }
}

fn rev_list<T>(xs: List<T>) -> List<T> {
    rev_acc([], xs)
}

fn is_ascii_space(c: Char) -> Bool {
    let code = rt::char_code(c);
    code == 32 || (code >= 9 && code <= 13)
}

/// Create a `BufReader` backed by an in-memory string.
pub fn reader_from_string(s: String) -> BufReader {
    {
        data: s,
        len: rt::str_len(s),
        pos: 0,
    }
}

/// Read an entire file into a `BufReader`, returning an explicit `Result`.
pub fn reader_from_file(path: String) -> Result<BufReader, String> {
    match rt::fs_read_to_string(path) {
        Ok(s) => Ok(reader_from_string(s)),
        Err(e) => Err(e),
    }
}

/// Read the next line from `r`, stripping trailing `\n` and optional `\r`.
/// Returns `None` once the reader has reached EOF.
pub fn read_line(r: BufReader) -> Option<String> {
    if r.pos >= r.len {
        None
    } else {
        let start = r.pos;
        let mut i = start;
        while i < r.len && rt::str_get(r.data, i) != '\n' {
            i = i + 1;
        }
        let end = if i > start && rt::str_get(r.data, i - 1) == '\r' {
            i - 1
        } else {
            i
        };
        if i < r.len {
            r.pos = i + 1;
        } else {
            r.pos = r.len;
        }
        Some(rt::str_sub(r.data, start, end - start))
    }
}

/// Read from `r` up to and including the first occurrence of `delim`.
/// If EOF is reached before finding `delim`, returns the remaining bytes.
/// Returns `None` if already at EOF.
pub fn read_until(r: BufReader, delim: Char) -> Option<String> {
    if r.pos >= r.len {
        None
    } else {
        let start = r.pos;
        let mut i = start;
        while i < r.len && rt::str_get(r.data, i) != delim {
            i = i + 1;
        }
        let next_pos = if i < r.len { i + 1 } else { r.len };
        r.pos = next_pos;
        Some(rt::str_sub(r.data, start, next_pos - start))
    }
}

/// Read up to `n` bytes from `r` (returns `""` if `n <= 0` or at EOF).
pub fn read_bytes(r: BufReader, n: Int) -> String {
    if n <= 0 || r.pos >= r.len {
        ""
    } else {
        let avail = r.len - r.pos;
        let take = if n < avail { n } else { avail };
        let start = r.pos;
        r.pos = start + take;
        rt::str_sub(r.data, start, take)
    }
}

/// Read all remaining unread bytes from `r` until EOF.
pub fn read_all(r: BufReader) -> String {
    if r.pos >= r.len {
        ""
    } else {
        let start = r.pos;
        r.pos = r.len;
        rt::str_sub(r.data, start, r.len - start)
    }
}

/// Return the number of unread bytes remaining in `r`.
pub fn remaining(r: BufReader) -> Int {
    if r.pos >= r.len { 0 } else { r.len - r.pos }
}

fn scan_lines_acc(r: BufReader, acc: List<String>) -> List<String> {
    match read_line(r) {
        None => rev_list(acc),
        Some(line) => scan_lines_acc(r, rt::list_cons(line, acc)),
    }
}

/// Split `s` into lines handling both `\r\n` and `\n`, dropping a trailing
/// empty line after a final newline (matching Go `bufio.Scanner`).
pub fn scan_lines(s: String) -> List<String> {
    scan_lines_acc(reader_from_string(s), [])
}

/// Split `s` into whitespace-delimited words, skipping empty tokens
/// (matching Go `bufio.ScanWords`).
pub fn scan_words(s: String) -> List<String> {
    let n = rt::str_len(s);
    let mut i = 0;
    let mut acc = [];
    while i < n {
        while i < n && is_ascii_space(rt::str_get(s, i)) {
            i = i + 1;
        }
        let start = i;
        while i < n && !is_ascii_space(rt::str_get(s, i)) {
            i = i + 1;
        }
        if i > start {
            acc = rt::list_cons(rt::str_sub(s, start, i - start), acc);
        }
    }
    rev_list(acc)
}

/// Create a new `BufWriter` with an initial buffer capacity in bytes.
pub fn writer_new(capacity: Int) -> BufWriter {
    let cap = if capacity < 0 { 0 } else { capacity };
    {
        buf: rt::buf_new(cap),
        written: 0,
    }
}

/// Append a string `s` to the writer's buffer.
pub fn write_str(w: BufWriter, s: String) -> Unit {
    rt::buf_push_str(w.buf, s);
    w.written = w.written + rt::str_len(s);
}

/// Append a string `s` followed by `\n` to the writer's buffer.
pub fn write_line(w: BufWriter, s: String) -> Unit {
    rt::buf_push_str(w.buf, s);
    rt::buf_push_char(w.buf, '\n');
    w.written = w.written + rt::str_len(s) + 1;
}

/// Append a single byte (lowest 8 bits of `b`) to the writer's buffer.
pub fn write_byte(w: BufWriter, b: Int) -> Unit {
    rt::buf_push_byte(w.buf, b);
    w.written = w.written + 1;
}

/// Return the total number of bytes written to `w`.
pub fn writer_len(w: BufWriter) -> Int {
    w.written
}

/// Return the buffered contents of `w` as a `String`.
pub fn flush_to_string(w: BufWriter) -> String {
    rt::buf_contents(w.buf)
}

/// Flush the buffered contents of `w` to the file at `path`.
pub fn flush_to_file(w: BufWriter, path: String) -> Result<Unit, String> {
    rt::fs_write_string(path, rt::buf_contents(w.buf))
}
