// std::csv — RFC 4180 CSV reader & writer in pure XCaml (Go `encoding/csv`)

use std::list;

/// Parse CSV text with a custom single-char delimiter (e.g. ',' or '\t').
pub fn parse_with_delimiter(input: String, delim: Char) -> Result<List<List<String>>, String> {
    let n = rt::str_len(input);
    let mut i = 0;
    let mut rows: List<List<String>> = [];
    let mut cur_row: List<String> = [];
    let mut err_msg = "";

    while i < n && rt::str_len(err_msg) == 0 {
        let field_buf = rt::buf_new(32);
        let c0 = rt::str_get(input, i);
        if c0 == '"' {
            // Quoted field
            i = i + 1;
            let mut closed = false;
            while i < n && !closed {
                let c = rt::str_get(input, i);
                if c == '"' {
                    if i + 1 < n && rt::str_get(input, i + 1) == '"' {
                        rt::buf_push_char(field_buf, '"');
                        i = i + 2;
                    } else {
                        closed = true;
                        i = i + 1;
                    }
                } else {
                    rt::buf_push_char(field_buf, c);
                    i = i + 1;
                }
            }
            if !closed {
                err_msg = "unterminated quoted field in CSV";
            } else {
                cur_row = rt::list_cons(rt::buf_contents(field_buf), cur_row);
                if i < n {
                    let next_c = rt::str_get(input, i);
                    if next_c == delim {
                        i = i + 1;
                        if i == n {
                            cur_row = rt::list_cons("", cur_row);
                        }
                    } else if next_c == '\r' {
                        i = i + 1;
                        if i < n && rt::str_get(input, i) == '\n' { i = i + 1; }
                        rows = rt::list_cons(list::rev(cur_row), rows);
                        cur_row = [];
                    } else if next_c == '\n' {
                        i = i + 1;
                        rows = rt::list_cons(list::rev(cur_row), rows);
                        cur_row = [];
                    } else {
                        err_msg = "unexpected character after closing quote in CSV";
                    }
                }
            }
        } else {
            // Unquoted field
            let mut done_field = false;
            while i < n && !done_field {
                let c = rt::str_get(input, i);
                if c == delim || c == '\n' || c == '\r' {
                    done_field = true;
                } else {
                    rt::buf_push_char(field_buf, c);
                    i = i + 1;
                }
            }
            cur_row = rt::list_cons(rt::buf_contents(field_buf), cur_row);
            if i < n {
                let sep = rt::str_get(input, i);
                if sep == delim {
                    i = i + 1;
                    if i == n {
                        cur_row = rt::list_cons("", cur_row);
                    }
                } else if sep == '\r' {
                    i = i + 1;
                    if i < n && rt::str_get(input, i) == '\n' { i = i + 1; }
                    rows = rt::list_cons(list::rev(cur_row), rows);
                    cur_row = [];
                } else if sep == '\n' {
                    i = i + 1;
                    rows = rt::list_cons(list::rev(cur_row), rows);
                    cur_row = [];
                }
            }
        }
    }

    if rt::str_len(err_msg) > 0 {
        Err(err_msg)
    } else {
        if !list::is_empty(cur_row) {
            rows = rt::list_cons(list::rev(cur_row), rows);
        }
        Ok(list::rev(rows))
    }
}

/// Parse RFC 4180 comma-separated CSV text (Go `csv.NewReader(...).ReadAll`).
pub fn parse(input: String) -> Result<List<List<String>>, String> {
    parse_with_delimiter(input, ',')
}

fn needs_quoting(field: String, delim: Char) -> Bool {
    let n = rt::str_len(field);
    let mut i = 0;
    let mut found = false;
    while i < n && !found {
        let c = rt::str_get(field, i);
        if c == delim || c == '"' || c == '\n' || c == '\r' {
            found = true;
        }
        i = i + 1;
    }
    found
}

fn format_field(field: String, delim: Char) -> String {
    if !needs_quoting(field, delim) {
        field
    } else {
        let n = rt::str_len(field);
        let buf = rt::buf_new(n + 4);
        rt::buf_push_char(buf, '"');
        let mut i = 0;
        while i < n {
            let c = rt::str_get(field, i);
            if c == '"' {
                rt::buf_push_str(buf, "\"\"");
            } else {
                rt::buf_push_char(buf, c);
            }
            i = i + 1;
        }
        rt::buf_push_char(buf, '"');
        rt::buf_contents(buf)
    }
}

/// Format a single CSV row with comma delimiter.
pub fn stringify_row(row: List<String>) -> String {
    let escaped = list::map(row, (f) => format_field(f, ','));
    rt::str_join(",", escaped)
}

/// Serialize a table of CSV rows to RFC 4180 text (Go `csv.NewWriter(...).WriteAll`).
pub fn stringify(rows: List<List<String>>) -> String {
    let lines = list::map(rows, (row) => stringify_row(row));
    rt::str_join("\n", lines)
}
