// std::net::netip — IPv4/IPv6 addresses & CIDR prefixes in pure XCaml (Go `net/netip` + Rust `std::net::IpAddr`)

use std::list;
use std::string;

pub type IpAddr =
    | V4(Int, Int, Int, Int)
    | V6(List<Int>);

pub type Prefix = {
    addr: IpAddr,
    bits: Int,
};

fn is_ascii_digit(c: Char) -> Bool {
    let code = rt::char_code(c);
    code >= 48 && code <= 57
}

fn hex_digit_val(c: Char) -> Option<Int> {
    let code = rt::char_code(c);
    if code >= 48 && code <= 57 { Some(code - 48) }
    else if code >= 65 && code <= 70 { Some(code - 55) }
    else if code >= 97 && code <= 102 { Some(code - 87) }
    else { None }
}

fn parse_decimal_uint(s: String, allow_leading_zero: Bool) -> Option<Int> {
    let n = rt::str_len(s);
    if n == 0 {
        None
    } else if !allow_leading_zero && n > 1 && rt::str_get(s, 0) == '0' {
        None
    } else {
        let mut i = 0;
        let mut acc = 0;
        let mut ok = true;
        while i < n && ok {
            let c = rt::str_get(s, i);
            if !is_ascii_digit(c) {
                ok = false;
            } else {
                acc = acc * 10 + (rt::char_code(c) - 48);
                if acc > 1000000 {
                    ok = false;
                }
            }
            i = i + 1;
        }
        if ok { Some(acc) } else { None }
    }
}

fn parse_v4_octets(s: String) -> Result<(Int, Int, Int, Int), String> {
    let parts = string::split(s, '.');
    match parts {
        [p0, p1, p2, p3] => {
            match (
                parse_decimal_uint(p0, false),
                parse_decimal_uint(p1, false),
                parse_decimal_uint(p2, false),
                parse_decimal_uint(p3, false),
            ) {
                (Some(a), Some(b), Some(c), Some(d)) => {
                    if a <= 255 && b <= 255 && c <= 255 && d <= 255 {
                        Ok((a, b, c, d))
                    } else {
                        Err("IPv4 octet out of range: " ++ s)
                    }
                },
                _ => Err("invalid IPv4 address: " ++ s),
            }
        },
        _ => Err("invalid IPv4 address: " ++ s),
    }
}

fn parse_hex_group(s: String) -> Option<Int> {
    let n = rt::str_len(s);
    if n == 0 || n > 4 {
        None
    } else {
        let mut i = 0;
        let mut acc = 0;
        let mut ok = true;
        while i < n && ok {
            match hex_digit_val(rt::str_get(s, i)) {
                Some(d) => {
                    acc = rt::bit_or(rt::bit_shl(acc, 4), d);
                },
                None => {
                    ok = false;
                },
            }
            i = i + 1;
        }
        if ok { Some(acc) } else { None }
    }
}

fn parse_v6_segments(segs: List<String>, allow_v4_tail: Bool, acc: List<Int>) -> Result<List<Int>, String> {
    match segs {
        [] => Ok(list::rev(acc)),
        [seg] => {
            if allow_v4_tail && string::contains(seg, ".") {
                match parse_v4_octets(seg) {
                    Ok((a, b, c, d)) => {
                        let g1 = rt::bit_or(rt::bit_shl(a, 8), b);
                        let g2 = rt::bit_or(rt::bit_shl(c, 8), d);
                        Ok(list::rev(rt::list_cons(g2, rt::list_cons(g1, acc))))
                    },
                    Err(e) => Err(e),
                }
            } else {
                match parse_hex_group(seg) {
                    Some(v) => Ok(list::rev(rt::list_cons(v, acc))),
                    None => Err("invalid IPv6 hex group: " ++ seg),
                }
            }
        },
        [seg, ..rest] => {
            match parse_hex_group(seg) {
                Some(v) => parse_v6_segments(rest, allow_v4_tail, rt::list_cons(v, acc)),
                None => Err("invalid IPv6 hex group: " ++ seg),
            }
        },
    }
}

fn make_zeros(n: Int) -> List<Int> {
    let mut i = 0;
    let mut acc: List<Int> = [];
    while i < n {
        acc = rt::list_cons(0, acc);
        i = i + 1;
    }
    acc
}

fn parse_v6_groups(s: String) -> Result<List<Int>, String> {
    let slen = rt::str_len(s);
    if slen < 2 {
        Err("invalid IPv6 address: " ++ s)
    } else {
        match string::index_of(s, "::") {
            None => {
                if rt::str_get(s, 0) == ':' || rt::str_get(s, slen - 1) == ':' {
                    Err("invalid IPv6 address: " ++ s)
                } else {
                    let parts = string::split(s, ':');
                    match parse_v6_segments(parts, true, []) {
                        Err(e) => Err(e),
                        Ok(groups) => {
                            if list::length(groups) == 8 {
                                Ok(groups)
                            } else {
                                Err("IPv6 address must have 8 groups: " ++ s)
                            }
                        },
                    }
                }
            },
            Some(idx) => {
                let left_str = rt::str_sub(s, 0, idx);
                let right_str = rt::str_sub(s, idx + 2, slen - idx - 2);
                let l_len = rt::str_len(left_str);
                let r_len = rt::str_len(right_str);
                if string::contains(right_str, "::") {
                    Err("IPv6 address contains multiple '::': " ++ s)
                } else if l_len > 0 && (rt::str_get(left_str, 0) == ':' || rt::str_get(left_str, l_len - 1) == ':') {
                    Err("invalid IPv6 address: " ++ s)
                } else if r_len > 0 && (rt::str_get(right_str, 0) == ':' || rt::str_get(right_str, r_len - 1) == ':') {
                    Err("invalid IPv6 address: " ++ s)
                } else {
                    let left_res = if l_len == 0 {
                        Ok([])
                    } else {
                        parse_v6_segments(string::split(left_str, ':'), false, [])
                    };
                    match left_res {
                        Err(e) => Err(e),
                        Ok(left_groups) => {
                            let right_res = if r_len == 0 {
                                Ok([])
                            } else {
                                parse_v6_segments(string::split(right_str, ':'), true, [])
                            };
                            match right_res {
                                Err(e) => Err(e),
                                Ok(right_groups) => {
                                    let total = list::length(left_groups) + list::length(right_groups);
                                    if total >= 8 {
                                        Err("too many groups in compressed IPv6 address: " ++ s)
                                    } else {
                                        let zeros = make_zeros(8 - total);
                                        Ok(list::append(left_groups, list::append(zeros, right_groups)))
                                    }
                                },
                            }
                        },
                    }
                }
            },
        }
    }
}

/// Parse an IPv4 or IPv6 address string (supports IPv6 `::` zero compression and IPv4-mapped tails).
pub fn parse_addr(s: String) -> Result<IpAddr, String> {
    if rt::str_len(s) == 0 {
        Err("empty IP address")
    } else if string::contains(s, ":") {
        match parse_v6_groups(s) {
            Ok(groups) => Ok(V6(groups)),
            Err(e) => Err(e),
        }
    } else if string::contains(s, ".") {
        match parse_v4_octets(s) {
            Ok((a, b, c, d)) => Ok(V4(a, b, c, d)),
            Err(e) => Err(e),
        }
    } else {
        Err("invalid IP address: " ++ s)
    }
}

fn normalize_v6_array(groups: List<Int>) -> Array<Int> {
    let arr = rt::arr_make(8, 0);
    let mut cur = groups;
    let mut i = 0;
    while i < 8 {
        match cur {
            [] => { i = 8; },
            [g, ..rest] => {
                rt::arr_set(arr, i, rt::bit_and(g, 0xFFFF));
                cur = rest;
                i = i + 1;
            },
        }
    }
    arr
}

/// Format an `IpAddr` into its canonical string representation (RFC 5952 for IPv6).
pub fn to_string(ip: IpAddr) -> String {
    match ip {
        V4(a, b, c, d) => {
            int_to_string(a) ++ "." ++ int_to_string(b) ++ "." ++ int_to_string(c) ++ "." ++ int_to_string(d)
        },
        V6(groups) => {
            let arr = normalize_v6_array(groups);
            // Find the longest run of consecutive zero groups of length >= 2 (leftmost wins ties).
            let mut best_start = -1;
            let mut best_len = 0;
            let mut cur_start = -1;
            let mut cur_len = 0;
            let mut i = 0;
            while i < 8 {
                if rt::arr_get(arr, i) == 0 {
                    if cur_start < 0 {
                        cur_start = i;
                        cur_len = 1;
                    } else {
                        cur_len = cur_len + 1;
                    }
                    if cur_len > best_len {
                        best_start = cur_start;
                        best_len = cur_len;
                    }
                } else {
                    cur_start = -1;
                    cur_len = 0;
                }
                i = i + 1;
            }
            if best_len < 2 {
                best_start = -1;
                best_len = 0;
            }
            let buf = rt::buf_new(40);
            let mut idx = 0;
            while idx < 8 {
                if idx == best_start {
                    rt::buf_push_str(buf, "::");
                    idx = idx + best_len;
                } else {
                    if idx > 0 && idx != best_start + best_len {
                        rt::buf_push_char(buf, ':');
                    }
                    rt::buf_push_str(buf, rt::int_to_hex(rt::arr_get(arr, idx)));
                    idx = idx + 1;
                }
            }
            rt::buf_contents(buf)
        },
    }
}

/// Return true if `ip` is an IPv4 address.
pub fn is_v4(ip: IpAddr) -> Bool {
    match ip {
        V4(_, _, _, _) => true,
        V6(_) => false,
    }
}

/// Return true if `ip` is an IPv6 address.
pub fn is_v6(ip: IpAddr) -> Bool {
    match ip {
        V4(_, _, _, _) => false,
        V6(_) => true,
    }
}

/// Return true if `ip` is a loopback address (`127.0.0.0/8` or `::1`).
pub fn is_loopback(ip: IpAddr) -> Bool {
    match ip {
        V4(a, _, _, _) => a == 127,
        V6(groups) => {
            match groups {
                [0, 0, 0, 0, 0, 0, 0, 1] => true,
                _ => false,
            }
        },
    }
}

/// Return true if `ip` is a private address (RFC 1918 `10/8`, `172.16/12`, `192.168/16`, or RFC 4193 `fc00::/7`).
pub fn is_private(ip: IpAddr) -> Bool {
    match ip {
        V4(a, b, _, _) => {
            a == 10
                || (a == 172 && b >= 16 && b <= 31)
                || (a == 192 && b == 168)
        },
        V6(groups) => {
            match groups {
                [g0, .._] => rt::bit_and(g0, 0xFE00) == 0xFC00,
                [] => false,
            }
        },
    }
}

/// Parse a CIDR prefix string (e.g. `"192.168.1.0/24"` or `"2001:db8::/32"`).
pub fn parse_prefix(s: String) -> Result<Prefix, String> {
    match string::index_of(s, "/") {
        None => Err("missing '/' in CIDR prefix: " ++ s),
        Some(slash_idx) => {
            let addr_str = rt::str_sub(s, 0, slash_idx);
            let bits_str = rt::str_sub(s, slash_idx + 1, rt::str_len(s) - slash_idx - 1);
            if string::contains(bits_str, "/") {
                Err("multiple '/' in CIDR prefix: " ++ s)
            } else {
                match parse_addr(addr_str) {
                    Err(e) => Err(e),
                    Ok(ip) => {
                        match parse_decimal_uint(bits_str, false) {
                            None => Err("invalid prefix length: " ++ bits_str),
                            Some(bits) => {
                                let max_bits = if is_v4(ip) { 32 } else { 128 };
                                if bits >= 0 && bits <= max_bits {
                                    Ok({ addr: ip, bits: bits })
                                } else {
                                    Err("prefix length out of range: " ++ bits_str)
                                }
                            },
                        }
                    },
                }
            }
        },
    }
}

fn v4_to_bytes(a: Int, b: Int, c: Int, d: Int) -> Array<Int> {
    let arr = rt::arr_make(4, 0);
    rt::arr_set(arr, 0, rt::bit_and(a, 255));
    rt::arr_set(arr, 1, rt::bit_and(b, 255));
    rt::arr_set(arr, 2, rt::bit_and(c, 255));
    rt::arr_set(arr, 3, rt::bit_and(d, 255));
    arr
}

fn v6_to_bytes(groups: List<Int>) -> Array<Int> {
    let g_arr = normalize_v6_array(groups);
    let arr = rt::arr_make(16, 0);
    let mut i = 0;
    while i < 8 {
        let g = rt::arr_get(g_arr, i);
        rt::arr_set(arr, i * 2, rt::bit_and(rt::bit_shr(g, 8), 255));
        rt::arr_set(arr, i * 2 + 1, rt::bit_and(g, 255));
        i = i + 1;
    }
    arr
}

fn match_prefix_bytes(a: Array<Int>, b: Array<Int>, bits: Int) -> Bool {
    let full_bytes = bits / 8;
    let rem_bits = bits % 8;
    let mut i = 0;
    let mut ok = true;
    while i < full_bytes && ok {
        if rt::arr_get(a, i) != rt::arr_get(b, i) {
            ok = false;
        }
        i = i + 1;
    }
    if ok && rem_bits > 0 {
        let shift = 8 - rem_bits;
        if rt::bit_shr(rt::arr_get(a, full_bytes), shift) != rt::bit_shr(rt::arr_get(b, full_bytes), shift) {
            ok = false;
        }
    }
    ok
}

/// Return true if CIDR prefix `p` contains IP address `ip`.
pub fn prefix_contains(p: Prefix, ip: IpAddr) -> Bool {
    match (p.addr, ip) {
        (V4(pa, pb, pc, pd), V4(ia, ib, ic, id)) => {
            if p.bits < 0 || p.bits > 32 {
                false
            } else {
                match_prefix_bytes(v4_to_bytes(pa, pb, pc, pd), v4_to_bytes(ia, ib, ic, id), p.bits)
            }
        },
        (V6(pg), V6(ig)) => {
            if p.bits < 0 || p.bits > 128 {
                false
            } else {
                match_prefix_bytes(v6_to_bytes(pg), v6_to_bytes(ig), p.bits)
            }
        },
        _ => false,
    }
}
