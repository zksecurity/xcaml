/// Standard library `std::text::tabwriter` — Go `text/tabwriter`-style
/// elastic tab-stop column alignment in pure XCaml.

use std::collections::list;
use std::text::string;

/// Counts visible Unicode scalar values (UTF-8 codepoints) in `s` so multi-byte
/// UTF-8 cells align cleanly alongside ASCII cells.
fn cell_width(s: String) -> Int {
    let n = rt::str_len(s);
    let mut i = 0;
    let mut count = 0;
    while i < n {
        let b = rt::str_byte_at(s, i);
        if rt::bit_and(b, 0xC0) != 0x80 {
            count = count + 1;
        }
        i = i + 1;
    }
    count
}

fn update_row_widths(widths: Array<Int>, col: Int, cells: List<String>) -> Unit {
    match cells {
        [] => (),
        [cell, ..tl] => {
            let w = cell_width(cell);
            let cur: Int = rt::arr_get(widths, col);
            if w > cur {
                rt::arr_set(widths, col, w);
            }
            update_row_widths(widths, col + 1, tl)
        },
    }
}

fn emit_row(
    buf: rt::Buffer,
    widths: Array<Int>,
    min_w: Int,
    pad: Int,
    col: Int,
    cells: List<String>,
) -> Unit {
    match cells {
        [] => (),
        [cell] => {
            rt::buf_push_str(buf, cell);
        },
        [cell, ..tl] => {
            rt::buf_push_str(buf, cell);
            let col_max: Int = rt::arr_get(widths, col);
            let target = max(col_max + pad, min_w);
            let spaces = target - cell_width(cell);
            if spaces > 0 {
                rt::buf_push_str(buf, rt::str_make(spaces, ' '));
            }
            emit_row(buf, widths, min_w, pad, col + 1, tl)
        },
    }
}

fn emit_rows(
    buf: rt::Buffer,
    widths: Array<Int>,
    min_w: Int,
    pad: Int,
    first: Bool,
    rows: List<List<String>>,
) -> Unit {
    match rows {
        [] => (),
        [row, ..tl] => {
            if !first {
                rt::buf_push_char(buf, '\n');
            }
            emit_row(buf, widths, min_w, pad, 0, row);
            emit_rows(buf, widths, min_w, pad, false, tl)
        },
    }
}

/// Formats a table of rows into aligned columns.
/// Computes the maximum cell width for each column across all rows and
/// right-pads every cell except the last column in each row to at least
/// `max(col_max + padding, min_width)` characters.
pub fn format_rows(rows: List<List<String>>, min_width: Int, padding: Int) -> String {
    if list::is_empty(rows) {
        ""
    } else {
        let min_w = max(0, min_width);
        let pad = max(0, padding);
        let max_cols = list::fold(rows, 0, (acc, row) => max(acc, list::length(row)));
        let widths = rt::arr_make(max(1, max_cols), 0);
        list::for_each(rows, (row) => update_row_widths(widths, 0, row));
        let buf = rt::buf_new(128);
        emit_rows(buf, widths, min_w, pad, true, rows);
        rt::buf_contents(buf)
    }
}

/// Formats tab-separated lines (`\n`-delimited rows, `\t`-delimited cells)
/// into cleanly aligned columns.
pub fn format_tsv(input: String, min_width: Int, padding: Int) -> String {
    if string::is_empty(input) {
        ""
    } else {
        let lines = string::split(input, '\n');
        let rows = list::map(lines, (line) => string::split(line, '\t'));
        format_rows(rows, min_width, padding)
    }
}
