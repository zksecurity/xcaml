/// Standard library `std::encoding::asn1` — DER ASN.1 parser & encoder
/// (Go `encoding/asn1`-inspired) in pure XCaml.
use std::list;
use std::string;

pub type DerValue =
    | DerBool(Bool)
    | DerInt(String)
    | DerBitString(Int, String)
    | DerOctetString(String)
    | DerNull
    | DerOid(String)
    | DerUtf8(String)
    | DerPrintable(String)
    | DerIA5(String)
    | DerUtcTime(String)
    | DerGenTime(String)
    | DerSequence(List<DerValue>)
    | DerSet(List<DerValue>)
    | DerContext(Int, Bool, String)
    | DerRaw(Int, String);

// =========================================================================
// DER length & base-128 VLQ helpers
// =========================================================================

fn decode_length(data: String, pos: Int, limit: Int) -> Result<(Int, Int), String> {
    if pos >= limit {
        Err("unexpected EOF reading DER length")
    } else {
        let first = rt::str_byte_at(data, pos);
        if first < 128 {
            if pos + 1 + first > limit {
                Err("DER content exceeds buffer length")
            } else {
                Ok((first, pos + 1))
            }
        } else if first == 128 {
            Err("indefinite DER length is not supported")
        } else {
            let num_bytes = rt::bit_and(first, 127);
            if num_bytes > 7 {
                Err("DER length field too large")
            } else if pos + 1 + num_bytes > limit {
                Err("unexpected EOF reading long DER length")
            } else {
                let mut i = 0;
                let mut len = 0;
                while i < num_bytes {
                    let b = rt::str_byte_at(data, pos + 1 + i);
                    len = rt::bit_or(rt::bit_shl(len, 8), b);
                    i = i + 1;
                }
                let content_start = pos + 1 + num_bytes;
                if content_start + len > limit {
                    Err("DER long content exceeds buffer length")
                } else {
                    Ok((len, content_start))
                }
            }
        }
    }
}

fn push_der_length(buf: rt::Buffer, len: Int) -> Unit {
    if len < 128 {
        rt::buf_push_byte(buf, len);
    } else {
        let mut bytes_rev: List<Int> = [];
        let mut rem = len;
        while rem > 0 {
            bytes_rev = list::cons(rt::bit_and(rem, 255), bytes_rev);
            rem = rt::bit_shr(rem, 8);
        }
        let k = list::length(bytes_rev);
        rt::buf_push_byte(buf, rt::bit_or(128, k));
        list::for_each(bytes_rev, (b) => {
            rt::buf_push_byte(buf, b);
        });
    }
}

fn read_vlq(data: String, pos: Int, limit: Int) -> Result<(Int, Int), String> {
    if pos >= limit {
        Err("unexpected EOF reading DER base-128 integer")
    } else {
        let mut i = pos;
        let mut val = 0;
        let mut done = false;
        let mut steps = 0;
        let mut err_msg = "";
        while i < limit && !done && err_msg == "" {
            if steps > 8 {
                err_msg = "DER base-128 integer overflow";
            } else {
                let b = rt::str_byte_at(data, i);
                val = rt::bit_or(rt::bit_shl(val, 7), rt::bit_and(b, 127));
                i = i + 1;
                steps = steps + 1;
                if rt::bit_and(b, 128) == 0 {
                    done = true;
                }
            }
        }
        if err_msg != "" {
            Err(err_msg)
        } else if !done {
            Err("unterminated DER base-128 integer")
        } else {
            Ok((val, i))
        }
    }
}

fn push_vlq(buf: rt::Buffer, val: Int) -> Unit {
    if val == 0 {
        rt::buf_push_byte(buf, 0);
    } else {
        let mut chunks: List<Int> = [];
        let mut rem = val;
        while rem > 0 {
            chunks = list::cons(rt::bit_and(rem, 127), chunks);
            rem = rt::bit_shr(rem, 7);
        }
        let mut cur = chunks;
        let mut go = true;
        while go {
            match cur {
                [] => { go = false; },
                [last] => {
                    rt::buf_push_byte(buf, last);
                    go = false;
                },
                [hd, ..tl] => {
                    rt::buf_push_byte(buf, rt::bit_or(hd, 128));
                    cur = tl;
                },
            }
        }
    }
}

fn decode_oid(content: String) -> Result<String, String> {
    let n = string::length(content);
    if n == 0 {
        Err("empty DER OID")
    } else {
        match read_vlq(content, 0, n) {
            Err(e) => Err(e),
            Ok((first_val, next_pos)) => {
                let arc0 = if first_val < 40 {
                    0
                } else if first_val < 80 {
                    1
                } else {
                    2
                };
                let arc1 = if arc0 == 0 {
                    first_val
                } else if arc0 == 1 {
                    first_val - 40
                } else {
                    first_val - 80
                };
                let mut parts_rev: List<String> = [int_to_string(arc1), int_to_string(arc0)];
                let mut pos = next_pos;
                let mut err_msg = "";
                while pos < n && err_msg == "" {
                    match read_vlq(content, pos, n) {
                        Err(e) => { err_msg = e; },
                        Ok((v, np)) => {
                            parts_rev = list::cons(int_to_string(v), parts_rev);
                            pos = np;
                        },
                    }
                }
                if err_msg != "" {
                    Err(err_msg)
                } else {
                    Ok(string::join(".", list::rev(parts_rev)))
                }
            },
        }
    }
}

fn encode_oid_content(dot_str: String) -> String {
    let segs = string::split(dot_str, '.');
    let nums = list::map(segs, (s) => {
        match rt::parse_int(s) {
            Some(v) => v,
            None => 0,
        }
    });
    match nums {
        [a0, a1, ..rest] => {
            let buf = rt::buf_new(16);
            push_vlq(buf, a0 * 40 + a1);
            list::for_each(rest, (v) => {
                push_vlq(buf, v);
            });
            rt::buf_contents(buf)
        },
        _ => "",
    }
}

// =========================================================================
// DER recursive decoder
// =========================================================================

fn decode_children(data: String, start: Int, limit: Int, acc: List<DerValue>) -> Result<List<DerValue>, String> {
    if start >= limit {
        Ok(list::rev(acc))
    } else {
        match decode_at(data, start, limit) {
            Err(e) => Err(e),
            Ok((v, next)) => decode_children(data, next, limit, list::cons(v, acc)),
        }
    }
}

fn decode_at(data: String, pos: Int, limit: Int) -> Result<(DerValue, Int), String> {
    if pos >= limit {
        Err("unexpected EOF reading DER tag")
    } else {
        let tag_byte = rt::str_byte_at(data, pos);
        let tag_class = rt::bit_and(tag_byte, 192); // 0xC0
        let constructed = rt::bit_and(tag_byte, 32) != 0; // 0x20
        let low_tag = rt::bit_and(tag_byte, 31); // 0x1F

        let tag_res =
            if tag_class == 128 && low_tag == 31 {
                read_vlq(data, pos + 1, limit)
            } else {
                Ok((low_tag, pos + 1))
            };

        match tag_res {
            Err(e) => Err(e),
            Ok((tag_num, len_pos)) =>
                match decode_length(data, len_pos, limit) {
                    Err(e) => Err(e),
                    Ok((content_len, content_start)) => {
                        let content_end = content_start + content_len;
                        if tag_class == 128 {
                            // Context-specific tag [tag_num]
                            let content = rt::str_sub(data, content_start, content_len);
                            Ok((DerContext(tag_num, constructed, content), content_end))
                        } else if tag_byte == 1 {
                            // BOOLEAN
                            if content_len != 1 {
                                Err("DER BOOLEAN must have length 1")
                            } else {
                                let b = rt::str_byte_at(data, content_start) != 0;
                                Ok((DerBool(b), content_end))
                            }
                        } else if tag_byte == 2 {
                            // INTEGER
                            let content = rt::str_sub(data, content_start, content_len);
                            Ok((DerInt(content), content_end))
                        } else if tag_byte == 3 {
                            // BIT STRING
                            if content_len < 1 {
                                Err("DER BIT STRING must have at least 1 byte")
                            } else {
                                let unused = rt::str_byte_at(data, content_start);
                                if unused > 7 {
                                    Err("DER BIT STRING unused bits must be 0..7")
                                } else {
                                    let bits = rt::str_sub(data, content_start + 1, content_len - 1);
                                    Ok((DerBitString(unused, bits), content_end))
                                }
                            }
                        } else if tag_byte == 4 {
                            // OCTET STRING
                            Ok((DerOctetString(rt::str_sub(data, content_start, content_len)), content_end))
                        } else if tag_byte == 5 {
                            // NULL
                            if content_len != 0 {
                                Err("DER NULL must have length 0")
                            } else {
                                Ok((DerNull, content_end))
                            }
                        } else if tag_byte == 6 {
                            // OBJECT IDENTIFIER
                            let raw_oid = rt::str_sub(data, content_start, content_len);
                            match decode_oid(raw_oid) {
                                Err(e) => Err(e),
                                Ok(s) => Ok((DerOid(s), content_end)),
                            }
                        } else if tag_byte == 12 {
                            // UTF8String (0x0C)
                            Ok((DerUtf8(rt::str_sub(data, content_start, content_len)), content_end))
                        } else if tag_byte == 19 {
                            // PrintableString (0x13)
                            Ok((DerPrintable(rt::str_sub(data, content_start, content_len)), content_end))
                        } else if tag_byte == 22 {
                            // IA5String (0x16)
                            Ok((DerIA5(rt::str_sub(data, content_start, content_len)), content_end))
                        } else if tag_byte == 23 {
                            // UTCTime (0x17)
                            Ok((DerUtcTime(rt::str_sub(data, content_start, content_len)), content_end))
                        } else if tag_byte == 24 {
                            // GeneralizedTime (0x18)
                            Ok((DerGenTime(rt::str_sub(data, content_start, content_len)), content_end))
                        } else if tag_byte == 48 {
                            // SEQUENCE (0x30)
                            match decode_children(data, content_start, content_end, []) {
                                Err(e) => Err(e),
                                Ok(items) => Ok((DerSequence(items), content_end)),
                            }
                        } else if tag_byte == 49 {
                            // SET (0x31)
                            match decode_children(data, content_start, content_end, []) {
                                Err(e) => Err(e),
                                Ok(items) => Ok((DerSet(items), content_end)),
                            }
                        } else {
                            let content = rt::str_sub(data, content_start, content_len);
                            Ok((DerRaw(tag_byte, content), content_end))
                        }
                    },
                },
        }
    }
}

/// Decodes a DER-encoded ASN.1 value.
pub fn decode(data: String) -> Result<DerValue, String> {
    let n = string::length(data);
    if n == 0 {
        Err("empty DER input")
    } else {
        match decode_at(data, 0, n) {
            Err(e) => Err(e),
            Ok((val, next)) =>
                if next != n {
                    Err("trailing bytes after DER value")
                } else {
                    Ok(val)
                },
        }
    }
}

// =========================================================================
// DER encoder
// =========================================================================

fn wrap_tlv(tag: Int, content: String) -> String {
    let clen = string::length(content);
    let buf = rt::buf_new(clen + 6);
    rt::buf_push_byte(buf, tag);
    push_der_length(buf, clen);
    rt::buf_push_str(buf, content);
    rt::buf_contents(buf)
}

fn encode_items(items: List<DerValue>) -> String {
    let buf = rt::buf_new(64);
    list::for_each(items, (item) => {
        rt::buf_push_str(buf, encode(item));
    });
    rt::buf_contents(buf)
}

/// Encodes a `DerValue` into canonical DER bytes.
pub fn encode(val: DerValue) -> String {
    match val {
        DerBool(true) => wrap_tlv(1, rt::str_from_byte(255)),
        DerBool(false) => wrap_tlv(1, rt::str_from_byte(0)),
        DerInt(raw) => wrap_tlv(2, raw),
        DerBitString(unused, bits) => {
            let blen = string::length(bits);
            let buf = rt::buf_new(blen + 1);
            rt::buf_push_byte(buf, unused);
            rt::buf_push_str(buf, bits);
            wrap_tlv(3, rt::buf_contents(buf))
        },
        DerOctetString(raw) => wrap_tlv(4, raw),
        DerNull => wrap_tlv(5, ""),
        DerOid(dot_str) => wrap_tlv(6, encode_oid_content(dot_str)),
        DerUtf8(s) => wrap_tlv(12, s),
        DerPrintable(s) => wrap_tlv(19, s),
        DerIA5(s) => wrap_tlv(22, s),
        DerUtcTime(s) => wrap_tlv(23, s),
        DerGenTime(s) => wrap_tlv(24, s),
        DerSequence(items) => wrap_tlv(48, encode_items(items)),
        DerSet(items) => wrap_tlv(49, encode_items(items)),
        DerContext(tag_num, constructed, content) => {
            let clen = string::length(content);
            let buf = rt::buf_new(clen + 8);
            let cbit = if constructed { 32 } else { 0 };
            if tag_num < 31 {
                rt::buf_push_byte(buf, rt::bit_or(rt::bit_or(128, cbit), tag_num));
            } else {
                rt::buf_push_byte(buf, rt::bit_or(rt::bit_or(128, cbit), 31));
                push_vlq(buf, tag_num);
            }
            push_der_length(buf, clen);
            rt::buf_push_str(buf, content);
            rt::buf_contents(buf)
        },
        DerRaw(tag, content) => wrap_tlv(tag, content),
    }
}
