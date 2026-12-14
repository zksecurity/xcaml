// std::compress — RFC 1951 DEFLATE, RFC 1950 ZLIB, and RFC 1952 GZIP in pure XCaml
// Translated from Go `compress/flate`, `compress/zlib`, and `compress/gzip`.

use std::bytes;
use std::hash;

// ======================================================================
// RFC 1951 Static Tables (Length, Distance, Code-Length Order)
// ======================================================================

fn length_base() -> Array<Int> {
    rt::arr_of_list([
        3, 4, 5, 6, 7, 8, 9, 10,
        11, 13, 15, 17, 19, 23, 27, 31,
        35, 43, 51, 59, 67, 83, 99, 115,
        131, 163, 195, 227, 258,
    ])
}

fn length_extra() -> Array<Int> {
    rt::arr_of_list([
        0, 0, 0, 0, 0, 0, 0, 0,
        1, 1, 1, 1, 2, 2, 2, 2,
        3, 3, 3, 3, 4, 4, 4, 4,
        5, 5, 5, 5, 0,
    ])
}

fn dist_base() -> Array<Int> {
    rt::arr_of_list([
        1, 2, 3, 4, 5, 7, 9, 13,
        17, 25, 33, 49, 65, 97, 129, 193,
        257, 385, 513, 769, 1025, 1537, 2049, 3073,
        4097, 6145, 8193, 12289, 16385, 24577,
    ])
}

fn dist_extra() -> Array<Int> {
    rt::arr_of_list([
        0, 0, 0, 0, 1, 1, 2, 2,
        3, 3, 4, 4, 5, 5, 6, 6,
        7, 7, 8, 8, 9, 9, 10, 10,
        11, 11, 12, 12, 13, 13,
    ])
}

fn codelen_order() -> Array<Int> {
    rt::arr_of_list([
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
    ])
}

// ======================================================================
// Bit Reader (LSB-first bit stream)
// ======================================================================

type BitReader = {
    data: String,
    len: Int,
    mut pos: Int,
    mut bits: Int,
    mut nbits: Int,
};

fn br_new(data: String, start_pos: Int) -> BitReader {
    {
        data: data,
        len: rt::str_len(data),
        pos: start_pos,
        bits: 0,
        nbits: 0,
    }
}

fn br_read_bit(br: BitReader) -> Int {
    if br.nbits == 0 {
        if br.pos >= br.len {
            -1
        } else {
            br.bits = rt::str_byte_at(br.data, br.pos);
            br.pos = br.pos + 1;
            br.nbits = 8;
            let b = rt::bit_and(br.bits, 1);
            br.bits = rt::bit_shr(br.bits, 1);
            br.nbits = br.nbits - 1;
            b
        }
    } else {
        let b = rt::bit_and(br.bits, 1);
        br.bits = rt::bit_shr(br.bits, 1);
        br.nbits = br.nbits - 1;
        b
    }
}

fn br_read_bits(br: BitReader, count: Int) -> Result<Int, String> {
    if count == 0 {
        Ok(0)
    } else {
        let mut eof = false;
        while br.nbits < count && !eof {
            if br.pos >= br.len {
                eof = true;
            } else {
                let byte_val = rt::str_byte_at(br.data, br.pos);
                br.bits = rt::bit_or(br.bits, rt::bit_shl(byte_val, br.nbits));
                br.pos = br.pos + 1;
                br.nbits = br.nbits + 8;
            }
        }
        if eof {
            Err("deflate: unexpected EOF")
        } else {
            let mask = rt::bit_shl(1, count) - 1;
            let v = rt::bit_and(br.bits, mask);
            br.bits = rt::bit_shr(br.bits, count);
            br.nbits = br.nbits - count;
            Ok(v)
        }
    }
}

fn br_align_byte(br: BitReader) -> Unit {
    let whole = br.nbits / 8;
    br.pos = br.pos - whole;
    br.bits = 0;
    br.nbits = 0;
}

fn br_read_u16_le(br: BitReader) -> Result<Int, String> {
    if br.pos + 2 > br.len {
        Err("deflate: unexpected EOF in stored block header")
    } else {
        let lo = rt::str_byte_at(br.data, br.pos);
        let hi = rt::str_byte_at(br.data, br.pos + 1);
        br.pos = br.pos + 2;
        Ok(rt::bit_or(rt::bit_shl(hi, 8), lo))
    }
}

// ======================================================================
// Canonical Huffman Decoder (RFC 1951 §3.2.2)
// ======================================================================

type HuffTree = {
    counts: Array<Int>,
    symbols: Array<Int>,
};

fn build_huff(lengths: Array<Int>, num_syms: Int) -> Result<HuffTree, String> {
    let counts = rt::arr_make(16, 0);
    let mut err = "";
    let mut i = 0;
    while i < num_syms && err == "" {
        let l: Int = rt::arr_get(lengths, i);
        if l < 0 || l > 15 {
            err = "deflate: invalid Huffman code length";
        } else if l > 0 {
            let cur: Int = rt::arr_get(counts, l);
            rt::arr_set(counts, l, cur + 1);
        }
        i = i + 1;
    }

    if err != "" {
        Err(err)
    } else {
        let mut left = 1;
        let mut b = 1;
        while b <= 15 && err == "" {
            let c: Int = rt::arr_get(counts, b);
            left = left * 2 - c;
            if left < 0 {
                err = "deflate: oversubscribed Huffman tree";
            }
            b = b + 1;
        }
        if err != "" {
            Err(err)
        } else {
            let offsets = rt::arr_make(16, 0);
            let mut total = 0;
            let mut k = 1;
            while k <= 15 {
                rt::arr_set(offsets, k, total);
                let c: Int = rt::arr_get(counts, k);
                total = total + c;
                k = k + 1;
            }
            let symbols = rt::arr_make(total, 0);
            let mut s = 0;
            while s < num_syms {
                let l: Int = rt::arr_get(lengths, s);
                if l > 0 {
                    let off: Int = rt::arr_get(offsets, l);
                    rt::arr_set(symbols, off, s);
                    rt::arr_set(offsets, l, off + 1);
                }
                s = s + 1;
            }
            Ok({ counts: counts, symbols: symbols })
        }
    }
}

fn decode_huff(br: BitReader, tree: HuffTree) -> Result<Int, String> {
    let mut code = 0;
    let mut first = 0;
    let mut index = 0;
    let mut len = 1;
    let mut found = -1;
    let mut eof = false;
    while len <= 15 && found < 0 && !eof {
        let bit = br_read_bit(br);
        if bit < 0 {
            eof = true;
        } else {
            code = code * 2 + bit;
            let c: Int = rt::arr_get(tree.counts, len);
            if code - c < first {
                found = rt::arr_get(tree.symbols, index + (code - first));
            } else {
                index = index + c;
                first = (first + c) * 2;
                len = len + 1;
            }
        }
    }
    if eof {
        Err("deflate: unexpected EOF in Huffman stream")
    } else if found < 0 {
        Err("deflate: invalid Huffman code")
    } else {
        Ok(found)
    }
}

fn build_fixed_lit_tree() -> HuffTree {
    let lens = rt::arr_make(288, 0);
    let mut i = 0;
    while i <= 143 { rt::arr_set(lens, i, 8); i = i + 1; }
    while i <= 255 { rt::arr_set(lens, i, 9); i = i + 1; }
    while i <= 279 { rt::arr_set(lens, i, 7); i = i + 1; }
    while i <= 287 { rt::arr_set(lens, i, 8); i = i + 1; }
    match build_huff(lens, 288) {
        Ok(t) => t,
        Err(_) => { counts: rt::arr_make(16, 0), symbols: rt::arr_make(0, 0) },
    }
}

fn build_fixed_dist_tree() -> HuffTree {
    let lens = rt::arr_make(32, 5);
    match build_huff(lens, 32) {
        Ok(t) => t,
        Err(_) => { counts: rt::arr_make(16, 0), symbols: rt::arr_make(0, 0) },
    }
}

// ======================================================================
// Sliding Window Output State
// ======================================================================

type InflateOut = {
    buf: rt::Buffer,
    win: Array<Int>,
    mut pos: Int,
};

fn out_push_byte(out: InflateOut, b: Int) -> Unit {
    rt::buf_push_byte(out.buf, b);
    rt::arr_set(out.win, rt::bit_and(out.pos, 32767), b);
    out.pos = out.pos + 1;
}

fn out_copy_match(out: InflateOut, length: Int, dist: Int) -> Result<Unit, String> {
    if dist < 1 || dist > 32768 || dist > out.pos {
        Err("deflate: invalid back-reference distance")
    } else {
        let mut k = 0;
        while k < length {
            let b: Int = rt::arr_get(out.win, rt::bit_and(out.pos - dist, 32767));
            out_push_byte(out, b);
            k = k + 1;
        }
        Ok(())
    }
}

// ======================================================================
// Block Decoders (Stored, Fixed Huffman, Dynamic Huffman)
// ======================================================================

fn decode_stored_block(br: BitReader, out: InflateOut) -> Result<Unit, String> {
    br_align_byte(br);
    match br_read_u16_le(br) {
        Err(e) => Err(e),
        Ok(blen) => match br_read_u16_le(br) {
            Err(e) => Err(e),
            Ok(nlen) => {
                if rt::bit_and(rt::bit_xor(blen, nlen), 65535) != 65535 {
                    Err("deflate: stored block length check failed")
                } else if br.pos + blen > br.len {
                    Err("deflate: unexpected EOF in stored block data")
                } else {
                    let mut i = 0;
                    while i < blen {
                        out_push_byte(out, rt::str_byte_at(br.data, br.pos + i));
                        i = i + 1;
                    }
                    br.pos = br.pos + blen;
                    Ok(())
                }
            },
        },
    }
}

fn decode_huffman_block(
    br: BitReader,
    out: InflateOut,
    lit_tree: HuffTree,
    dist_tree: HuffTree,
    lbase: Array<Int>,
    lextra: Array<Int>,
    dbase: Array<Int>,
    dextra: Array<Int>,
) -> Result<Unit, String> {
    let mut done = false;
    let mut err = "";
    while !done && err == "" {
        match decode_huff(br, lit_tree) {
            Err(e) => { err = e; },
            Ok(sym) => {
                if sym < 256 {
                    out_push_byte(out, sym);
                } else if sym == 256 {
                    done = true;
                } else if sym <= 285 {
                    let lidx = sym - 257;
                    let base_len: Int = rt::arr_get(lbase, lidx);
                    let eb: Int = rt::arr_get(lextra, lidx);
                    match br_read_bits(br, eb) {
                        Err(e) => { err = e; },
                        Ok(extra_l) => {
                            let match_len = base_len + extra_l;
                            match decode_huff(br, dist_tree) {
                                Err(e) => { err = e; },
                                Ok(dsym) => {
                                    if dsym < 0 || dsym > 29 {
                                        err = "deflate: invalid distance symbol";
                                    } else {
                                        let base_dist: Int = rt::arr_get(dbase, dsym);
                                        let deb: Int = rt::arr_get(dextra, dsym);
                                        match br_read_bits(br, deb) {
                                            Err(e) => { err = e; },
                                            Ok(extra_d) => {
                                                let dist = base_dist + extra_d;
                                                match out_copy_match(out, match_len, dist) {
                                                    Err(e) => { err = e; },
                                                    Ok(_) => (),
                                                }
                                            },
                                        }
                                    }
                                },
                            }
                        },
                    }
                } else {
                    err = "deflate: invalid literal/length symbol";
                }
            },
        }
    }
    if err != "" { Err(err) } else { Ok(()) }
}

fn decode_dynamic_block(
    br: BitReader,
    out: InflateOut,
    lbase: Array<Int>,
    lextra: Array<Int>,
    dbase: Array<Int>,
    dextra: Array<Int>,
) -> Result<Unit, String> {
    match br_read_bits(br, 5) {
        Err(e) => Err(e),
        Ok(hlit_raw) => match br_read_bits(br, 5) {
            Err(e) => Err(e),
            Ok(hdist_raw) => match br_read_bits(br, 4) {
                Err(e) => Err(e),
                Ok(hclen_raw) => {
                    let hlit = hlit_raw + 257;
                    let hdist = hdist_raw + 1;
                    let hclen = hclen_raw + 4;
                    if hlit > 286 || hdist > 30 {
                        // RFC 1951 allows HDIST up to 32 (codes 30-31 unused), HLIT up to 286
                        if hlit > 286 || hdist > 32 {
                            Err("deflate: invalid dynamic Huffman header counts")
                        } else {
                            decode_dynamic_trees(br, out, hlit, hdist, hclen, lbase, lextra, dbase, dextra)
                        }
                    } else {
                        decode_dynamic_trees(br, out, hlit, hdist, hclen, lbase, lextra, dbase, dextra)
                    }
                },
            },
        },
    }
}

fn decode_dynamic_trees(
    br: BitReader,
    out: InflateOut,
    hlit: Int,
    hdist: Int,
    hclen: Int,
    lbase: Array<Int>,
    lextra: Array<Int>,
    dbase: Array<Int>,
    dextra: Array<Int>,
) -> Result<Unit, String> {
    let order = codelen_order();
    let cl_lens = rt::arr_make(19, 0);
    let mut err = "";
    let mut i = 0;
    while i < hclen && err == "" {
        match br_read_bits(br, 3) {
            Err(e) => { err = e; },
            Ok(v) => {
                let idx: Int = rt::arr_get(order, i);
                rt::arr_set(cl_lens, idx, v);
            },
        }
        i = i + 1;
    }
    if err != "" {
        Err(err)
    } else {
        match build_huff(cl_lens, 19) {
            Err(e) => Err(e),
            Ok(cl_tree) => {
                let total = hlit + hdist;
                let all_lens = rt::arr_make(total, 0);
                let mut pos = 0;
                while pos < total && err == "" {
                    match decode_huff(br, cl_tree) {
                        Err(e) => { err = e; },
                        Ok(sym) => {
                            if sym < 16 {
                                rt::arr_set(all_lens, pos, sym);
                                pos = pos + 1;
                            } else if sym == 16 {
                                if pos == 0 {
                                    err = "deflate: repeat previous code length at start";
                                } else {
                                    match br_read_bits(br, 2) {
                                        Err(e) => { err = e; },
                                        Ok(rep_raw) => {
                                            let rep = rep_raw + 3;
                                            if pos + rep > total {
                                                err = "deflate: code length repeat overflows table";
                                            } else {
                                                let prev_val: Int = rt::arr_get(all_lens, pos - 1);
                                                let mut r = 0;
                                                while r < rep {
                                                    rt::arr_set(all_lens, pos, prev_val);
                                                    pos = pos + 1;
                                                    r = r + 1;
                                                }
                                            }
                                        },
                                    }
                                }
                            } else if sym == 17 {
                                match br_read_bits(br, 3) {
                                    Err(e) => { err = e; },
                                    Ok(rep_raw) => {
                                        let rep = rep_raw + 3;
                                        if pos + rep > total {
                                            err = "deflate: zero length repeat overflows table";
                                        } else {
                                            let mut r = 0;
                                            while r < rep {
                                                rt::arr_set(all_lens, pos, 0);
                                                pos = pos + 1;
                                                r = r + 1;
                                            }
                                        }
                                    },
                                }
                            } else if sym == 18 {
                                match br_read_bits(br, 7) {
                                    Err(e) => { err = e; },
                                    Ok(rep_raw) => {
                                        let rep = rep_raw + 11;
                                        if pos + rep > total {
                                            err = "deflate: zero length repeat overflows table";
                                        } else {
                                            let mut r = 0;
                                            while r < rep {
                                                rt::arr_set(all_lens, pos, 0);
                                                pos = pos + 1;
                                                r = r + 1;
                                            }
                                        }
                                    },
                                }
                            } else {
                                err = "deflate: invalid code length symbol";
                            }
                        },
                    }
                }
                if err != "" {
                    Err(err)
                } else {
                    let eob_len: Int = rt::arr_get(all_lens, 256);
                    if eob_len == 0 {
                        Err("deflate: missing end-of-block symbol in dynamic tree")
                    } else {
                        let lit_lens = rt::arr_make(hlit, 0);
                        let mut k = 0;
                        while k < hlit {
                            let v: Int = rt::arr_get(all_lens, k);
                            rt::arr_set(lit_lens, k, v);
                            k = k + 1;
                        }
                        let dist_lens = rt::arr_make(hdist, 0);
                        let mut j = 0;
                        while j < hdist {
                            let v: Int = rt::arr_get(all_lens, hlit + j);
                            rt::arr_set(dist_lens, j, v);
                            j = j + 1;
                        }
                        match build_huff(lit_lens, hlit) {
                            Err(e) => Err(e),
                            Ok(lit_tree) => match build_huff(dist_lens, hdist) {
                                Err(e) => Err(e),
                                Ok(dist_tree) => decode_huffman_block(
                                    br, out, lit_tree, dist_tree, lbase, lextra, dbase, dextra
                                ),
                            },
                        }
                    }
                }
            },
        }
    }
}

type InflateResult = {
    data: String,
    next_pos: Int,
};

fn deflate_decompress_from(data: String, start_pos: Int) -> Result<InflateResult, String> {
    let br = br_new(data, start_pos);
    let out = {
        buf: rt::buf_new(rt::str_len(data) * 2 + 64),
        win: rt::arr_make(32768, 0),
        pos: 0,
    };
    let lbase = length_base();
    let lextra = length_extra();
    let dbase = dist_base();
    let dextra = dist_extra();
    let fixed_lit = build_fixed_lit_tree();
    let fixed_dist = build_fixed_dist_tree();

    let mut is_final = false;
    let mut err = "";
    while !is_final && err == "" {
        match br_read_bits(br, 1) {
            Err(e) => { err = e; },
            Ok(bfinal) => match br_read_bits(br, 2) {
                Err(e) => { err = e; },
                Ok(btype) => {
                    is_final = bfinal != 0;
                    if btype == 0 {
                        match decode_stored_block(br, out) {
                            Err(e) => { err = e; },
                            Ok(_) => (),
                        }
                    } else if btype == 1 {
                        match decode_huffman_block(br, out, fixed_lit, fixed_dist, lbase, lextra, dbase, dextra) {
                            Err(e) => { err = e; },
                            Ok(_) => (),
                        }
                    } else if btype == 2 {
                        match decode_dynamic_block(br, out, lbase, lextra, dbase, dextra) {
                            Err(e) => { err = e; },
                            Ok(_) => (),
                        }
                    } else {
                        err = "deflate: invalid block type 3";
                    }
                },
            },
        }
    }
    if err != "" {
        Err(err)
    } else {
        br_align_byte(br);
        Ok({ data: rt::buf_contents(out.buf), next_pos: br.pos })
    }
}

/// Decompresses a raw RFC 1951 DEFLATE bitstream (supports stored, fixed, and dynamic blocks).
pub fn deflate_decompress(data: String) -> Result<String, String> {
    match deflate_decompress_from(data, 0) {
        Ok(res) => Ok(res.data),
        Err(e) => Err(e),
    }
}

// ======================================================================
// Bit Writer & RFC 1951 DEFLATE Compressor (LZ77 + Fixed Huffman)
// ======================================================================

type BitWriter = {
    buf: rt::Buffer,
    mut bits: Int,
    mut nbits: Int,
};

fn bw_new(cap: Int) -> BitWriter {
    {
        buf: rt::buf_new(cap),
        bits: 0,
        nbits: 0,
    }
}

fn bw_write_bits(bw: BitWriter, val: Int, count: Int) -> Unit {
    if count > 0 {
        let mask = rt::bit_shl(1, count) - 1;
        bw.bits = rt::bit_or(bw.bits, rt::bit_shl(rt::bit_and(val, mask), bw.nbits));
        bw.nbits = bw.nbits + count;
        while bw.nbits >= 8 {
            rt::buf_push_byte(bw.buf, rt::bit_and(bw.bits, 255));
            bw.bits = rt::bit_shr(bw.bits, 8);
            bw.nbits = bw.nbits - 8;
        }
    }
}

fn bw_flush(bw: BitWriter) -> Unit {
    if bw.nbits > 0 {
        rt::buf_push_byte(bw.buf, rt::bit_and(bw.bits, 255));
        bw.bits = 0;
        bw.nbits = 0;
    }
}

fn reverse_bits(code: Int, nbits: Int) -> Int {
    let mut res = 0;
    let mut c = code;
    let mut i = 0;
    while i < nbits {
        res = rt::bit_or(rt::bit_shl(res, 1), rt::bit_and(c, 1));
        c = rt::bit_shr(c, 1);
        i = i + 1;
    }
    res
}

fn bw_write_fixed_lit(bw: BitWriter, sym: Int) -> Unit {
    if sym <= 143 {
        bw_write_bits(bw, reverse_bits(48 + sym, 8), 8);
    } else if sym <= 255 {
        bw_write_bits(bw, reverse_bits(400 + (sym - 144), 9), 9);
    } else if sym <= 279 {
        bw_write_bits(bw, reverse_bits(sym - 256, 7), 7);
    } else {
        bw_write_bits(bw, reverse_bits(192 + (sym - 280), 8), 8);
    }
}

fn bw_write_length_dist(
    bw: BitWriter,
    match_len: Int,
    dist: Int,
    lbase: Array<Int>,
    lextra: Array<Int>,
    dbase: Array<Int>,
    dextra: Array<Int>,
) -> Unit {
    // Find length code (0..28 -> symbols 257..285)
    let mut lidx = 0;
    if match_len == 258 {
        lidx = 28;
    } else {
        let mut i = 0;
        while i < 28 {
            let b: Int = rt::arr_get(lbase, i);
            if b <= match_len {
                lidx = i;
            }
            i = i + 1;
        }
    }
    let lb: Int = rt::arr_get(lbase, lidx);
    let le: Int = rt::arr_get(lextra, lidx);
    bw_write_fixed_lit(bw, 257 + lidx);
    bw_write_bits(bw, match_len - lb, le);

    // Find distance code (0..29)
    let mut didx = 0;
    let mut j = 0;
    while j < 30 {
        let b: Int = rt::arr_get(dbase, j);
        if b <= dist {
            didx = j;
        }
        j = j + 1;
    }
    let db: Int = rt::arr_get(dbase, didx);
    let de: Int = rt::arr_get(dextra, didx);
    bw_write_bits(bw, reverse_bits(didx, 5), 5);
    bw_write_bits(bw, dist - db, de);
}

fn lz_hash3(data: String, pos: Int) -> Int {
    let b0 = rt::str_byte_at(data, pos);
    let b1 = rt::str_byte_at(data, pos + 1);
    let b2 = rt::str_byte_at(data, pos + 2);
    rt::bit_and((b0 * 257 + b1) * 257 + b2, 4095)
}

/// Compresses data into a raw RFC 1951 DEFLATE bitstream using LZ77 + fixed Huffman coding.
pub fn deflate_compress(data: String) -> String {
    let n = rt::str_len(data);
    let bw = bw_new(n + 16);
    let lbase = length_base();
    let lextra = length_extra();
    let dbase = dist_base();
    let dextra = dist_extra();

    // Block header: BFINAL=1 (1 bit), BTYPE=01 (fixed Huffman, 2 bits)
    bw_write_bits(bw, 1, 1);
    bw_write_bits(bw, 1, 2);

    let head = rt::arr_make(4096, -1);
    let prev = rt::arr_make(32768, -1);

    let mut pos = 0;
    while pos < n {
        let mut best_len = 0;
        let mut best_dist = 0;

        if pos + 3 <= n {
            let h = lz_hash3(data, pos);
            let b0 = rt::str_byte_at(data, pos);
            let b1 = rt::str_byte_at(data, pos + 1);
            let b2 = rt::str_byte_at(data, pos + 2);
            let max_len = if n - pos < 258 { n - pos } else { 258 };

            let mut cand: Int = rt::arr_get(head, h);
            let mut steps = 0;
            while cand >= 0 && steps < 64 && best_len < max_len {
                let dist = pos - cand;
                if dist <= 0 || dist > 32768 {
                    cand = -1;
                } else {
                    if rt::str_byte_at(data, cand) == b0
                        && rt::str_byte_at(data, cand + 1) == b1
                        && rt::str_byte_at(data, cand + 2) == b2 {
                        let mut mlen = 3;
                        while mlen < max_len
                            && rt::str_byte_at(data, cand + mlen) == rt::str_byte_at(data, pos + mlen) {
                            mlen = mlen + 1;
                        }
                        if mlen > best_len {
                            best_len = mlen;
                            best_dist = dist;
                        }
                    }
                    let next_cand: Int = rt::arr_get(prev, rt::bit_and(cand, 32767));
                    if next_cand >= cand {
                        cand = -1;
                    } else {
                        cand = next_cand;
                    }
                    steps = steps + 1;
                }
            }

            let old_head: Int = rt::arr_get(head, h);
            rt::arr_set(prev, rt::bit_and(pos, 32767), old_head);
            rt::arr_set(head, h, pos);
        }

        if best_len >= 3 {
            bw_write_length_dist(bw, best_len, best_dist, lbase, lextra, dbase, dextra);
            let mut k = 1;
            while k < best_len {
                let p = pos + k;
                if p + 3 <= n {
                    let hk = lz_hash3(data, p);
                    let oh: Int = rt::arr_get(head, hk);
                    rt::arr_set(prev, rt::bit_and(p, 32767), oh);
                    rt::arr_set(head, hk, p);
                }
                k = k + 1;
            }
            pos = pos + best_len;
        } else {
            bw_write_fixed_lit(bw, rt::str_byte_at(data, pos));
            pos = pos + 1;
        }
    }

    // End-of-block symbol (256)
    bw_write_fixed_lit(bw, 256);
    bw_flush(bw);
    rt::buf_contents(bw.buf)
}

// ======================================================================
// RFC 1950 ZLIB Format (Go `compress/zlib`)
// ======================================================================

/// Compresses data in RFC 1950 ZLIB format (2-byte header + DEFLATE + big-endian Adler-32).
pub fn zlib_compress(data: String) -> String {
    let deflated = deflate_compress(data);
    let checksum = hash::adler32(data);
    let buf = rt::buf_new(2 + rt::str_len(deflated) + 4);
    // CMF = 0x78 (CM=8 DEFLATE, CINFO=7 32K window), FLG = 0x9c (FCHECK valid: 0x789c % 31 == 0)
    rt::buf_push_byte(buf, 0x78);
    rt::buf_push_byte(buf, 0x9c);
    rt::buf_push_str(buf, deflated);
    rt::buf_push_str(buf, bytes::put_u32_be(checksum));
    rt::buf_contents(buf)
}

/// Decompresses RFC 1950 ZLIB data and verifies its Adler-32 checksum.
pub fn zlib_decompress(data: String) -> Result<String, String> {
    let n = rt::str_len(data);
    if n < 6 {
        Err("zlib: input too short")
    } else {
        let cmf = rt::str_byte_at(data, 0);
        let flg = rt::str_byte_at(data, 1);
        let cm = rt::bit_and(cmf, 15);
        let cinfo = rt::bit_and(rt::bit_shr(cmf, 4), 15);
        let fdict = rt::bit_and(rt::bit_shr(flg, 5), 1);
        if cm != 8 {
            Err("zlib: unsupported compression method")
        } else if cinfo > 7 {
            Err("zlib: invalid window size")
        } else if (cmf * 256 + flg) % 31 != 0 {
            Err("zlib: header checksum failed")
        } else if fdict != 0 {
            Err("zlib: preset dictionary not supported")
        } else {
            match deflate_decompress_from(data, 2) {
                Err(e) => Err(e),
                Ok(res) => {
                    if res.next_pos + 4 > n {
                        Err("zlib: truncated Adler-32 trailer")
                    } else {
                        match bytes::get_u32_be(data, res.next_pos) {
                            None => Err("zlib: missing Adler-32 trailer"),
                            Some(expected) => {
                                let actual = hash::adler32(res.data);
                                if actual != expected {
                                    Err("zlib: Adler-32 checksum mismatch")
                                } else {
                                    Ok(res.data)
                                }
                            },
                        }
                    }
                },
            }
        }
    }
}

// ======================================================================
// RFC 1952 GZIP Format (Go `compress/gzip`)
// ======================================================================

/// Compresses data in RFC 1952 GZIP format (10-byte header + DEFLATE + CRC-32 + ISIZE).
pub fn gzip_compress(data: String) -> String {
    let deflated = deflate_compress(data);
    let crc = hash::crc32_ieee(data);
    let isize = rt::u32_of_int(rt::str_len(data));
    let buf = rt::buf_new(10 + rt::str_len(deflated) + 8);
    // 10-byte GZIP header
    rt::buf_push_byte(buf, 0x1f); // ID1
    rt::buf_push_byte(buf, 0x8b); // ID2
    rt::buf_push_byte(buf, 0x08); // CM = DEFLATE
    rt::buf_push_byte(buf, 0x00); // FLG = 0
    rt::buf_push_byte(buf, 0x00); // MTIME[0]
    rt::buf_push_byte(buf, 0x00); // MTIME[1]
    rt::buf_push_byte(buf, 0x00); // MTIME[2]
    rt::buf_push_byte(buf, 0x00); // MTIME[3]
    rt::buf_push_byte(buf, 0x00); // XFL
    rt::buf_push_byte(buf, 0xff); // OS = unknown
    rt::buf_push_str(buf, deflated);
    rt::buf_push_str(buf, bytes::put_u32_le(crc));
    rt::buf_push_str(buf, bytes::put_u32_le(isize));
    rt::buf_contents(buf)
}

/// Decompresses RFC 1952 GZIP data (supporting FEXTRA, FNAME, FCOMMENT, FHCRC) and verifies CRC-32 & ISIZE.
pub fn gzip_decompress(data: String) -> Result<String, String> {
    let n = rt::str_len(data);
    if n < 18 {
        Err("gzip: input too short")
    } else {
        let id1 = rt::str_byte_at(data, 0);
        let id2 = rt::str_byte_at(data, 1);
        let cm = rt::str_byte_at(data, 2);
        let flg = rt::str_byte_at(data, 3);
        if id1 != 0x1f || id2 != 0x8b {
            Err("gzip: invalid magic header")
        } else if cm != 8 {
            Err("gzip: unsupported compression method")
        } else if rt::bit_and(flg, 0xe0) != 0 {
            Err("gzip: reserved header flags set")
        } else {
            let mut pos = 10;
            let mut err = "";

            // FEXTRA (bit 2 = 0x04)
            if rt::bit_and(flg, 0x04) != 0 && err == "" {
                match bytes::get_u16_le(data, pos) {
                    None => { err = "gzip: truncated FEXTRA length"; },
                    Some(xlen) => {
                        if pos + 2 + xlen > n {
                            err = "gzip: truncated FEXTRA field";
                        } else {
                            pos = pos + 2 + xlen;
                        }
                    },
                }
            }

            // FNAME (bit 3 = 0x08): NUL-terminated string
            if rt::bit_and(flg, 0x08) != 0 && err == "" {
                let mut found = false;
                while pos < n && !found {
                    if rt::str_byte_at(data, pos) == 0 {
                        found = true;
                    }
                    pos = pos + 1;
                }
                if !found {
                    err = "gzip: unterminated FNAME field";
                }
            }

            // FCOMMENT (bit 4 = 0x10): NUL-terminated string
            if rt::bit_and(flg, 0x10) != 0 && err == "" {
                let mut found = false;
                while pos < n && !found {
                    if rt::str_byte_at(data, pos) == 0 {
                        found = true;
                    }
                    pos = pos + 1;
                }
                if !found {
                    err = "gzip: unterminated FCOMMENT field";
                }
            }

            // FHCRC (bit 1 = 0x02): 2-byte CRC16 of header
            if rt::bit_and(flg, 0x02) != 0 && err == "" {
                match bytes::get_u16_le(data, pos) {
                    None => { err = "gzip: truncated FHCRC field"; },
                    Some(hcrc) => {
                        let full_crc = hash::crc32_ieee(rt::str_sub(data, 0, pos));
                        let expected_hcrc = rt::u32_to_int(rt::u32_and(full_crc, 0xffffu32));
                        if hcrc != expected_hcrc {
                            err = "gzip: header CRC16 mismatch";
                        } else {
                            pos = pos + 2;
                        }
                    },
                }
            }

            if err != "" {
                Err(err)
            } else {
                match deflate_decompress_from(data, pos) {
                    Err(e) => Err(e),
                    Ok(res) => {
                        if res.next_pos + 8 > n {
                            Err("gzip: truncated trailer")
                        } else {
                            match bytes::get_u32_le(data, res.next_pos) {
                                None => Err("gzip: missing CRC-32 trailer"),
                                Some(expected_crc) => match bytes::get_u32_le(data, res.next_pos + 4) {
                                    None => Err("gzip: missing ISIZE trailer"),
                                    Some(expected_isize) => {
                                        let actual_crc = hash::crc32_ieee(res.data);
                                        let actual_isize = rt::u32_of_int(rt::str_len(res.data));
                                        if actual_crc != expected_crc {
                                            Err("gzip: CRC-32 checksum mismatch")
                                        } else if actual_isize != expected_isize {
                                            Err("gzip: ISIZE mismatch")
                                        } else {
                                            Ok(res.data)
                                        }
                                    },
                                },
                            }
                        }
                    },
                }
            }
        }
    }
}
