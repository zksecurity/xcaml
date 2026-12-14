// std::net::websocket — RFC 6455 WebSocket handshake & framing in pure XCaml

use std::bytes;
use std::collections::numarray;
use std::core::option;
use std::encoding;
use std::string;

pub type Opcode =
    | Continuation
    | Text
    | Binary
    | Close
    | Ping
    | Pong;

pub type Frame = {
    fin: Bool,
    opcode: Opcode,
    masked: Bool,
    payload: String,
};

/// FIPS 180-4 SHA-1 returning the raw 20-byte digest.
pub fn sha1_bytes(msg: String) -> String {
    let msg_len = rt::str_len(msg);
    let bit_len = rt::u64_of_int(msg_len) * 8u64;

    // Pad message: msg || 0x80 || 0x00... || 64-bit big-endian bit length
    let rem = (msg_len + 1) % 64;
    let pad_zeros = if rem <= 56 { 56 - rem } else { 120 - rem };
    let buf = rt::buf_new(msg_len + 1 + pad_zeros + 8);
    rt::buf_push_str(buf, msg);
    rt::buf_push_byte(buf, 0x80);
    let mut z = 0;
    while z < pad_zeros {
        rt::buf_push_byte(buf, 0);
        z = z + 1;
    }
    rt::buf_push_str(buf, bytes::put_u64_be(bit_len));
    let padded = rt::buf_contents(buf);
    let total_len = rt::str_len(padded);

    let mut h0 = 0x67452301u32;
    let mut h1 = 0xEFCDAB89u32;
    let mut h2 = 0x98BADCFEu32;
    let mut h3 = 0x10325476u32;
    let mut h4 = 0xC3D2E1F0u32;

    let w = numarray::u32_make(80, 0u32);
    let mut off = 0;
    while off < total_len {
        let mut i = 0;
        while i < 16 {
            let word = bytes::get_u32_be(padded, off + i * 4).unwrap_or(0u32);
            numarray::u32_set_unchecked(w, i, word);
            i = i + 1;
        }
        while i < 80 {
            let w3 = numarray::u32_get_unchecked(w, i - 3);
            let w8 = numarray::u32_get_unchecked(w, i - 8);
            let w14 = numarray::u32_get_unchecked(w, i - 14);
            let w16 = numarray::u32_get_unchecked(w, i - 16);
            let xored = rt::u32_xor(rt::u32_xor(w3, w8), rt::u32_xor(w14, w16));
            numarray::u32_set_unchecked(w, i, rt::u32_rotl(xored, 1));
            i = i + 1;
        }

        let mut a = h0;
        let mut b = h1;
        let mut c = h2;
        let mut d = h3;
        let mut e = h4;

        let mut r = 0;
        while r < 80 {
            let f = if r < 20 {
                rt::u32_or(rt::u32_and(b, c), rt::u32_and(rt::u32_not(b), d))
            } else if r < 40 {
                rt::u32_xor(rt::u32_xor(b, c), d)
            } else if r < 60 {
                rt::u32_or(rt::u32_or(rt::u32_and(b, c), rt::u32_and(b, d)), rt::u32_and(c, d))
            } else {
                rt::u32_xor(rt::u32_xor(b, c), d)
            };
            let k = if r < 20 {
                0x5A827999u32
            } else if r < 40 {
                0x6ED9EBA1u32
            } else if r < 60 {
                0x8F1BBCDCu32
            } else {
                0xCA62C1D6u32
            };
            let wr = numarray::u32_get_unchecked(w, r);
            let rot_a = rt::u32_rotl(a, 5);
            let temp = rot_a + f + e + k + wr;
            e = d;
            d = c;
            c = rt::u32_rotl(b, 30);
            b = a;
            a = temp;
            r = r + 1;
        }

        h0 = h0 + a;
        h1 = h1 + b;
        h2 = h2 + c;
        h3 = h3 + d;
        h4 = h4 + e;
        off = off + 64;
    }

    let out = rt::buf_new(20);
    rt::buf_push_str(out, bytes::put_u32_be(h0));
    rt::buf_push_str(out, bytes::put_u32_be(h1));
    rt::buf_push_str(out, bytes::put_u32_be(h2));
    rt::buf_push_str(out, bytes::put_u32_be(h3));
    rt::buf_push_str(out, bytes::put_u32_be(h4));
    rt::buf_contents(out)
}

/// FIPS 180-4 SHA-1 returning a lowercase 40-character hex digest.
pub fn sha1_hex(msg: String) -> String {
    encoding::hex_encode(sha1_bytes(msg))
}

/// Compute RFC 6455 Section 1.3 `Sec-WebSocket-Accept` header value from `Sec-WebSocket-Key`.
pub fn accept_key(client_key: String) -> String {
    let guid = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
    encoding::base64_encode(sha1_bytes(string::trim(client_key) ++ guid))
}

fn opcode_to_byte(op: Opcode) -> Int {
    match op {
        Continuation => 0x0,
        Text => 0x1,
        Binary => 0x2,
        Close => 0x8,
        Ping => 0x9,
        Pong => 0xA,
    }
}

fn byte_to_opcode(code: Int) -> Option<Opcode> {
    match code {
        0x0 => Some(Continuation),
        0x1 => Some(Text),
        0x2 => Some(Binary),
        0x8 => Some(Close),
        0x9 => Some(Ping),
        0xA => Some(Pong),
        _ => None,
    }
}

fn xor_mask_payload(payload: String, m0: Int, m1: Int, m2: Int, m3: Int) -> String {
    let n = rt::str_len(payload);
    let buf = rt::buf_new(n);
    let mut i = 0;
    while i < n {
        let mb = match i % 4 {
            0 => m0,
            1 => m1,
            2 => m2,
            _ => m3,
        };
        rt::buf_push_byte(buf, rt::bit_xor(rt::str_byte_at(payload, i), mb));
        i = i + 1;
    }
    rt::buf_contents(buf)
}

/// Encode an RFC 6455 WebSocket frame into wire bytes, optionally masking with a 4-byte key.
pub fn encode_frame(frame: Frame, mask_key4: Option<String>) -> String {
    let plen = rt::str_len(frame.payload);
    let (use_mask, m0, m1, m2, m3) = match mask_key4 {
        Some(key) => {
            let klen = rt::str_len(key);
            let b0 = if klen > 0 { rt::str_byte_at(key, 0) } else { 0 };
            let b1 = if klen > 1 { rt::str_byte_at(key, 1) } else { 0 };
            let b2 = if klen > 2 { rt::str_byte_at(key, 2) } else { 0 };
            let b3 = if klen > 3 { rt::str_byte_at(key, 3) } else { 0 };
            (true, b0, b1, b2, b3)
        },
        None => {
            if frame.masked { (true, 0, 0, 0, 0) }
            else { (false, 0, 0, 0, 0) }
        },
    };

    let buf = rt::buf_new(14 + plen);
    let fin_bit = if frame.fin { 0x80 } else { 0 };
    rt::buf_push_byte(buf, rt::bit_or(fin_bit, opcode_to_byte(frame.opcode)));

    let mask_bit = if use_mask { 0x80 } else { 0 };
    if plen < 126 {
        rt::buf_push_byte(buf, rt::bit_or(mask_bit, plen));
    } else if plen <= 65535 {
        rt::buf_push_byte(buf, rt::bit_or(mask_bit, 126));
        rt::buf_push_str(buf, bytes::put_u16_be(plen));
    } else {
        rt::buf_push_byte(buf, rt::bit_or(mask_bit, 127));
        rt::buf_push_str(buf, bytes::put_u64_be(rt::u64_of_int(plen)));
    }

    if use_mask {
        rt::buf_push_byte(buf, m0);
        rt::buf_push_byte(buf, m1);
        rt::buf_push_byte(buf, m2);
        rt::buf_push_byte(buf, m3);
        rt::buf_push_str(buf, xor_mask_payload(frame.payload, m0, m1, m2, m3));
    } else {
        rt::buf_push_str(buf, frame.payload);
    }

    rt::buf_contents(buf)
}

/// Decode one RFC 6455 WebSocket frame from wire bytes, returning `(frame, bytes_consumed)`.
pub fn decode_frame(raw: String) -> Result<(Frame, Int), String> {
    let n = rt::str_len(raw);
    if n < 2 {
        Err("incomplete WebSocket frame header")
    } else {
        let b0 = rt::str_byte_at(raw, 0);
        let b1 = rt::str_byte_at(raw, 1);
        let fin = rt::bit_and(b0, 0x80) != 0;
        let op_byte = rt::bit_and(b0, 0x0F);
        match byte_to_opcode(op_byte) {
            None => Err("unknown WebSocket opcode: " ++ int_to_string(op_byte)),
            Some(opcode) => {
                let masked = rt::bit_and(b1, 0x80) != 0;
                let len7 = rt::bit_and(b1, 0x7F);
                let len_res = if len7 < 126 {
                    Ok((len7, 2))
                } else if len7 == 126 {
                    match bytes::get_u16_be(raw, 2) {
                        Some(l) => Ok((l, 4)),
                        None => Err("incomplete 16-bit WebSocket payload length"),
                    }
                } else {
                    if n < 10 {
                        Err("incomplete 64-bit WebSocket payload length")
                    } else if rt::bit_and(rt::str_byte_at(raw, 2), 0x80) != 0 {
                        Err("invalid 64-bit WebSocket payload length (MSB set)")
                    } else {
                        match bytes::get_u64_be(raw, 2) {
                            None => Err("incomplete 64-bit WebSocket payload length"),
                            Some(u64_len) => match uint64_to_int(u64_len) {
                                Some(l) => if l >= 0 { Ok((l, 10)) } else { Err("WebSocket payload length overflow") },
                                None => Err("WebSocket payload length exceeds Int range"),
                            },
                        }
                    }
                };
                match len_res {
                    Err(e) => Err(e),
                    Ok((plen, hdr_end)) => {
                        let mask_end = if masked { hdr_end + 4 } else { hdr_end };
                        if mask_end > n {
                            Err("incomplete WebSocket masking key")
                        } else if plen < 0 || plen > n - mask_end {
                            Err("incomplete WebSocket payload")
                        } else {
                            let raw_payload = rt::str_sub(raw, mask_end, plen);
                            let payload = if masked {
                                let m0 = rt::str_byte_at(raw, hdr_end);
                                let m1 = rt::str_byte_at(raw, hdr_end + 1);
                                let m2 = rt::str_byte_at(raw, hdr_end + 2);
                                let m3 = rt::str_byte_at(raw, hdr_end + 3);
                                xor_mask_payload(raw_payload, m0, m1, m2, m3)
                            } else {
                                raw_payload
                            };
                            let frame: Frame = {
                                fin: fin,
                                opcode: opcode,
                                masked: masked,
                                payload: payload,
                            };
                            Ok((frame, mask_end + plen))
                        }
                    },
                }
            },
        }
    }
}
