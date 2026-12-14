// std::archive — POSIX ustar TAR and PKWARE ZIP archives in pure XCaml
// Translated from Go `archive/tar` and `archive/zip`.

use std::bytes;
use std::compress;
use std::hash;
use std::list;

/// A single archived file entry (name + raw file content bytes).
pub type Entry = {
    name: String,
    data: String,
};

// ======================================================================
// POSIX ustar TAR (Go `archive/tar`)
// ======================================================================

fn tar_write_str(hdr: Array<Int>, off: Int, max_len: Int, s: String) -> Unit {
    let slen = rt::str_len(s);
    let n = if slen < max_len { slen } else { max_len };
    let mut i = 0;
    while i < n {
        rt::arr_set(hdr, off + i, rt::str_byte_at(s, i));
        i = i + 1;
    }
}

fn tar_write_octal(hdr: Array<Int>, off: Int, width: Int, val: Int) -> Unit {
    // Write (width - 1) octal digits zero-padded, followed by NUL terminator
    let digits = width - 1;
    let mut v = val;
    let mut i = digits - 1;
    while i >= 0 {
        rt::arr_set(hdr, off + i, 48 + rt::bit_and(v, 7));
        v = rt::bit_shr(v, 3);
        i = i - 1;
    }
    rt::arr_set(hdr, off + digits, 0);
}

fn tar_split_ustar_name(name: String) -> (String, String) {
    let n = rt::str_len(name);
    if n <= 100 {
        ("", name)
    } else {
        // Find a '/' split so prefix <= 155 and suffix <= 100
        let mut split_idx = -1;
        let mut i = if n - 101 > 0 { n - 101 } else { 1 };
        let limit = if n - 1 < 155 { n - 1 } else { 155 };
        while i <= limit {
            if rt::str_byte_at(name, i) == 47 { // '/'
                split_idx = i;
            }
            i = i + 1;
        }
        if split_idx > 0 && n - split_idx - 1 <= 100 {
            (rt::str_sub(name, 0, split_idx), rt::str_sub(name, split_idx + 1, n - split_idx - 1))
        } else {
            ("", rt::str_sub(name, 0, 100))
        }
    }
}

fn tar_push_zeros(buf: rt::Buffer, count: Int) -> Unit {
    let mut i = 0;
    while i < count {
        rt::buf_push_byte(buf, 0);
        i = i + 1;
    }
}

fn tar_write_entry(buf: rt::Buffer, entry: Entry) -> Unit {
    let hdr = rt::arr_make(512, 0);
    let data_len = rt::str_len(entry.data);
    let (prefix, short_name) = tar_split_ustar_name(entry.name);

    // 0..99: name
    tar_write_str(hdr, 0, 100, short_name);
    // 100..107: mode = "0000644\0" (0o644 = 420)
    tar_write_octal(hdr, 100, 8, 420);
    // 108..115: uid = "0000000\0"
    tar_write_octal(hdr, 108, 8, 0);
    // 116..123: gid = "0000000\0"
    tar_write_octal(hdr, 116, 8, 0);
    // 124..135: size (11 octal digits + NUL)
    tar_write_octal(hdr, 124, 12, data_len);
    // 136..147: mtime = "00000000000\0"
    tar_write_octal(hdr, 136, 12, 0);
    // 148..155: chksum placeholder = 8 ASCII spaces
    let mut c = 148;
    while c < 156 {
        rt::arr_set(hdr, c, 32);
        c = c + 1;
    }
    // 156: typeflag = '0' (regular file)
    rt::arr_set(hdr, 156, 48);
    // 257..262: magic = "ustar\0"
    tar_write_str(hdr, 257, 5, "ustar");
    rt::arr_set(hdr, 262, 0);
    // 263..264: version = "00"
    rt::arr_set(hdr, 263, 48);
    rt::arr_set(hdr, 264, 48);
    // 329..336: devmajor, 337..344: devminor
    tar_write_octal(hdr, 329, 8, 0);
    tar_write_octal(hdr, 337, 8, 0);
    // 345..499: ustar prefix
    if rt::str_len(prefix) > 0 {
        tar_write_str(hdr, 345, 155, prefix);
    }

    // Compute unsigned byte checksum
    let mut sum = 0;
    let mut k = 0;
    while k < 512 {
        let bv: Int = rt::arr_get(hdr, k);
        sum = sum + bv;
        k = k + 1;
    }
    // Format checksum as 6 octal digits + NUL + space
    tar_write_octal(hdr, 148, 7, sum);
    rt::arr_set(hdr, 155, 32);

    // Emit 512-byte header
    let mut j = 0;
    while j < 512 {
        let bv: Int = rt::arr_get(hdr, j);
        rt::buf_push_byte(buf, bv);
        j = j + 1;
    }
    // Emit data + 512-byte alignment padding
    rt::buf_push_str(buf, entry.data);
    let rem = data_len % 512;
    if rem != 0 {
        tar_push_zeros(buf, 512 - rem);
    }
}

/// Creates a POSIX ustar TAR archive from a list of entries.
pub fn tar_create(entries: List<Entry>) -> String {
    let buf = rt::buf_new(2048);
    list::for_each(entries, (e) => tar_write_entry(buf, e));
    // Two 512-byte zero blocks mark end-of-archive
    tar_push_zeros(buf, 1024);
    rt::buf_contents(buf)
}

fn tar_is_zero_block(raw: String, off: Int) -> Bool {
    let mut i = 0;
    let mut all_zero = true;
    while i < 512 && all_zero {
        if rt::str_byte_at(raw, off + i) != 0 {
            all_zero = false;
        }
        i = i + 1;
    }
    all_zero
}

fn tar_read_cstr(raw: String, off: Int, max_len: Int) -> String {
    let mut len = 0;
    let mut done = false;
    while len < max_len && !done {
        if rt::str_byte_at(raw, off + len) == 0 {
            done = true;
        } else {
            len = len + 1;
        }
    }
    rt::str_sub(raw, off, len)
}

fn tar_parse_octal(raw: String, off: Int, width: Int) -> Result<Int, String> {
    if width > 0 && rt::bit_and(rt::str_byte_at(raw, off), 0x80) != 0 {
        // GNU base-256 positive integer encoding
        let mut acc = rt::bit_and(rt::str_byte_at(raw, off), 0x7f);
        let mut i = 1;
        while i < width {
            acc = acc * 256 + rt::str_byte_at(raw, off + i);
            i = i + 1;
        }
        Ok(acc)
    } else {
        let mut i = 0;
        // Skip leading spaces and NULs
        while i < width && (rt::str_byte_at(raw, off + i) == 32 || rt::str_byte_at(raw, off + i) == 0) {
            i = i + 1;
        }
        let mut acc = 0;
        let mut err = "";
        let mut done = false;
        while i < width && !done && err == "" {
            let b = rt::str_byte_at(raw, off + i);
            if b == 0 || b == 32 {
                done = true;
            } else if b >= 48 && b <= 55 {
                acc = acc * 8 + (b - 48);
                i = i + 1;
            } else {
                err = "tar: invalid octal number in header";
            }
        }
        if err != "" { Err(err) } else { Ok(acc) }
    }
}

/// Extracts regular file entries from a POSIX ustar / GNU TAR archive.
pub fn tar_extract(raw: String) -> Result<List<Entry>, String> {
    let total = rt::str_len(raw);
    let mut pos = 0;
    let mut acc: List<Entry> = [];
    let mut done = false;
    let mut err = "";

    while pos < total && !done && err == "" {
        if pos + 512 > total {
            err = "tar: truncated header block";
        } else if tar_is_zero_block(raw, pos) {
            done = true;
        } else {
            // Verify header checksum
            match tar_parse_octal(raw, pos + 148, 8) {
                Err(e) => { err = e; },
                Ok(expected_sum) => {
                    let mut actual_sum = 0;
                    let mut i = 0;
                    while i < 512 {
                        if i >= 148 && i < 156 {
                            actual_sum = actual_sum + 32;
                        } else {
                            actual_sum = actual_sum + rt::str_byte_at(raw, pos + i);
                        }
                        i = i + 1;
                    }
                    if actual_sum != expected_sum {
                        err = "tar: header checksum mismatch";
                    } else {
                        match tar_parse_octal(raw, pos + 124, 12) {
                            Err(e) => { err = e; },
                            Ok(size) => {
                                let data_start = pos + 512;
                                if size < 0 || data_start + size > total {
                                    err = "tar: truncated file data";
                                } else {
                                    let short_name = tar_read_cstr(raw, pos, 100);
                                    let magic = rt::str_sub(raw, pos + 257, 5);
                                    let full_name = if magic == "ustar" {
                                        let prefix = tar_read_cstr(raw, pos + 345, 155);
                                        if rt::str_len(prefix) > 0 {
                                            prefix ++ "/" ++ short_name
                                        } else {
                                            short_name
                                        }
                                    } else {
                                        short_name
                                    };
                                    let typeflag = rt::str_byte_at(raw, pos + 156);
                                    // Regular file: '0' (48) or '\0' (0)
                                    if typeflag == 48 || typeflag == 0 {
                                        let content = rt::str_sub(raw, data_start, size);
                                        acc = rt::list_cons({ name: full_name, data: content }, acc);
                                    }
                                    let padded = ((size + 511) / 512) * 512;
                                    pos = data_start + padded;
                                }
                            },
                        }
                    }
                },
            }
        }
    }

    if err != "" {
        Err(err)
    } else {
        Ok(list::rev(acc))
    }
}

// ======================================================================
// PKWARE ZIP Archive (Go `archive/zip`)
// ======================================================================

type ZipCentralEntry = {
    name: String,
    crc: UInt32,
    comp_size: Int,
    uncomp_size: Int,
    method: Int,
    local_offset: Int,
};

/// Creates a ZIP archive using DEFLATE (method 8) compression and IEEE CRC-32 checksums.
pub fn zip_create(entries: List<Entry>) -> String {
    let buf = rt::buf_new(2048);
    let mut offset = 0;
    let mut cd_entries: List<ZipCentralEntry> = [];
    let mut count = 0;

    list::for_each(entries, (e) => {
        let name_len = rt::str_len(e.name);
        let uncomp_size = rt::str_len(e.data);
        let crc = hash::crc32_ieee(e.data);
        let compressed = compress::deflate_compress(e.data);
        let comp_size = rt::str_len(compressed);
        let method = 8; // DEFLATE
        let local_off = offset;

        // Local File Header (30 bytes + name)
        rt::buf_push_str(buf, bytes::put_u32_le(0x04034b50u32)); // PK\x03\x04
        rt::buf_push_str(buf, bytes::put_u16_le(20));            // version needed (2.0)
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // flags
        rt::buf_push_str(buf, bytes::put_u16_le(method));        // method = 8 (DEFLATE)
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // mod time
        rt::buf_push_str(buf, bytes::put_u16_le(0x0021));        // mod date (1980-01-01)
        rt::buf_push_str(buf, bytes::put_u32_le(crc));           // CRC-32
        rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(comp_size)));
        rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(uncomp_size)));
        rt::buf_push_str(buf, bytes::put_u16_le(name_len));
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // extra length
        rt::buf_push_str(buf, e.name);
        rt::buf_push_str(buf, compressed);

        offset = offset + 30 + name_len + comp_size;
        count = count + 1;
        cd_entries = rt::list_cons({
            name: e.name,
            crc: crc,
            comp_size: comp_size,
            uncomp_size: uncomp_size,
            method: method,
            local_offset: local_off,
        }, cd_entries);
    });

    let cd_offset = offset;
    let mut cd_size = 0;

    list::for_each(list::rev(cd_entries), (ce) => {
        let name_len = rt::str_len(ce.name);
        // Central Directory File Header (46 bytes + name)
        rt::buf_push_str(buf, bytes::put_u32_le(0x02014b50u32)); // PK\x01\x02
        rt::buf_push_str(buf, bytes::put_u16_le(20));            // version made by (2.0)
        rt::buf_push_str(buf, bytes::put_u16_le(20));            // version needed (2.0)
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // flags
        rt::buf_push_str(buf, bytes::put_u16_le(ce.method));
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // mod time
        rt::buf_push_str(buf, bytes::put_u16_le(0x0021));        // mod date (1980-01-01)
        rt::buf_push_str(buf, bytes::put_u32_le(ce.crc));
        rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(ce.comp_size)));
        rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(ce.uncomp_size)));
        rt::buf_push_str(buf, bytes::put_u16_le(name_len));
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // extra length
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // comment length
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // disk start
        rt::buf_push_str(buf, bytes::put_u16_le(0));             // internal attrs
        rt::buf_push_str(buf, bytes::put_u32_le(0u32));          // external attrs
        rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(ce.local_offset)));
        rt::buf_push_str(buf, ce.name);
        cd_size = cd_size + 46 + name_len;
    });

    // End of Central Directory Record (22 bytes)
    rt::buf_push_str(buf, bytes::put_u32_le(0x06054b50u32)); // PK\x05\x06
    rt::buf_push_str(buf, bytes::put_u16_le(0));             // disk number
    rt::buf_push_str(buf, bytes::put_u16_le(0));             // cd start disk
    rt::buf_push_str(buf, bytes::put_u16_le(count));         // entries on disk
    rt::buf_push_str(buf, bytes::put_u16_le(count));         // total entries
    rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(cd_size)));
    rt::buf_push_str(buf, bytes::put_u32_le(rt::u32_of_int(cd_offset)));
    rt::buf_push_str(buf, bytes::put_u16_le(0));             // comment length

    rt::buf_contents(buf)
}

fn zip_u16(raw: String, off: Int) -> Int {
    match bytes::get_u16_le(raw, off) {
        Some(v) => v,
        None => 0,
    }
}

fn zip_u32(raw: String, off: Int) -> UInt32 {
    match bytes::get_u32_le(raw, off) {
        Some(v) => v,
        None => 0u32,
    }
}

fn zip_find_eocd(raw: String) -> Option<Int> {
    let n = rt::str_len(raw);
    if n < 22 {
        None
    } else {
        let min_pos = if n - 22 - 65535 > 0 { n - 22 - 65535 } else { 0 };
        let mut pos = n - 22;
        let mut found = -1;
        while pos >= min_pos && found < 0 {
            if zip_u32(raw, pos) == 0x06054b50u32 {
                let comment_len = zip_u16(raw, pos + 20);
                if pos + 22 + comment_len == n {
                    found = pos;
                }
            }
            pos = pos - 1;
        }
        if found < 0 { None } else { Some(found) }
    }
}

/// Extracts entries from a ZIP archive (supports STORE method 0 and DEFLATE method 8, verifying CRC-32).
pub fn zip_extract(raw: String) -> Result<List<Entry>, String> {
    let n = rt::str_len(raw);
    match zip_find_eocd(raw) {
        None => Err("zip: end of central directory not found"),
        Some(eocd_pos) => {
            let num_entries = zip_u16(raw, eocd_pos + 10);
            let cd_size = rt::u32_to_int(zip_u32(raw, eocd_pos + 12));
            let cd_offset = rt::u32_to_int(zip_u32(raw, eocd_pos + 16));
            if cd_offset < 0 || cd_size < 0 || cd_offset + cd_size > eocd_pos {
                Err("zip: central directory out of bounds")
            } else {
                let mut cd_pos = cd_offset;
                let mut idx = 0;
                let mut acc: List<Entry> = [];
                let mut err = "";

                while idx < num_entries && err == "" {
                    if cd_pos + 46 > eocd_pos {
                        err = "zip: truncated central directory header";
                    } else if zip_u32(raw, cd_pos) != 0x02014b50u32 {
                        err = "zip: invalid central directory signature";
                    } else {
                        let method = zip_u16(raw, cd_pos + 10);
                        let crc = zip_u32(raw, cd_pos + 16);
                        let comp_size = rt::u32_to_int(zip_u32(raw, cd_pos + 20));
                        let uncomp_size = rt::u32_to_int(zip_u32(raw, cd_pos + 24));
                        let name_len = zip_u16(raw, cd_pos + 28);
                        let extra_len = zip_u16(raw, cd_pos + 30);
                        let comment_len = zip_u16(raw, cd_pos + 32);
                        let local_offset = rt::u32_to_int(zip_u32(raw, cd_pos + 42));

                        if cd_pos + 46 + name_len + extra_len + comment_len > eocd_pos {
                            err = "zip: central directory entry overflows archive";
                        } else {
                            let name = rt::str_sub(raw, cd_pos + 46, name_len);
                            cd_pos = cd_pos + 46 + name_len + extra_len + comment_len;

                            if local_offset < 0 || local_offset + 30 > n {
                                err = "zip: local file header out of bounds";
                            } else if zip_u32(raw, local_offset) != 0x04034b50u32 {
                                err = "zip: invalid local file header signature";
                            } else {
                                let lfh_name_len = zip_u16(raw, local_offset + 26);
                                let lfh_extra_len = zip_u16(raw, local_offset + 28);
                                let data_start = local_offset + 30 + lfh_name_len + lfh_extra_len;
                                if comp_size < 0 || data_start + comp_size > n {
                                    err = "zip: compressed entry data out of bounds";
                                } else {
                                    let comp_data = rt::str_sub(raw, data_start, comp_size);
                                    let plain_res = if method == 0 {
                                        Ok(comp_data)
                                    } else if method == 8 {
                                        compress::deflate_decompress(comp_data)
                                    } else {
                                        Err("zip: unsupported compression method")
                                    };
                                    match plain_res {
                                        Err(e) => { err = e; },
                                        Ok(plain) => {
                                            if rt::str_len(plain) != uncomp_size {
                                                err = "zip: uncompressed size mismatch";
                                            } else if hash::crc32_ieee(plain) != crc {
                                                err = "zip: CRC-32 checksum mismatch";
                                            } else {
                                                acc = rt::list_cons({ name: name, data: plain }, acc);
                                            }
                                        },
                                    }
                                }
                            }
                        }
                    }
                    idx = idx + 1;
                }

                if err != "" {
                    Err(err)
                } else {
                    Ok(list::rev(acc))
                }
            }
        },
    }
}
