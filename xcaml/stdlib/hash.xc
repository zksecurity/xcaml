// std::hash — Non-cryptographic hash functions & checksums in pure XCaml
// Translated from Go `hash/fnv`, `hash/crc32`, and `hash/adler32`.

/// FNV-1a 32-bit hash (Go `hash/fnv.New32a`).
pub fn fnv1a_32(data: String) -> UInt32 {
    let mut h: UInt32 = 0x811c9dc5u32;
    let prime: UInt32 = 0x01000193u32;
    let n = rt::str_len(data);
    let mut i = 0;
    while i < n {
        h = rt::u32_xor(h, rt::u32_of_int(rt::str_byte_at(data, i)));
        h = h * prime;
        i = i + 1;
    }
    h
}

/// FNV-1a 64-bit hash (Go `hash/fnv.New64a`).
pub fn fnv1a_64(data: String) -> UInt64 {
    let mut h: UInt64 = 0xcbf29ce484222325u64;
    let prime: UInt64 = 0x00000100000001b3u64;
    let n = rt::str_len(data);
    let mut i = 0;
    while i < n {
        h = rt::u64_xor(h, rt::u64_of_int(rt::str_byte_at(data, i)));
        h = h * prime;
        i = i + 1;
    }
    h
}

/// IEEE CRC-32 checksum (Go `hash/crc32.ChecksumIEEE`, polynomial 0xEDB88320).
pub fn crc32_ieee(data: String) -> UInt32 {
    let poly: UInt32 = 0xedb88320u32;
    let mut crc: UInt32 = 0xffffffffu32;
    let n = rt::str_len(data);
    let mut i = 0;
    while i < n {
        crc = rt::u32_xor(crc, rt::u32_of_int(rt::str_byte_at(data, i)));
        let mut bit = 0;
        while bit < 8 {
            let lsb = rt::u32_and(crc, 1u32);
            crc = rt::u32_shr(crc, 1);
            if lsb != 0u32 {
                crc = rt::u32_xor(crc, poly);
            }
            bit = bit + 1;
        }
        i = i + 1;
    }
    rt::u32_xor(crc, 0xffffffffu32)
}

/// Adler-32 checksum (Go `hash/adler32.Checksum`, RFC 1950).
pub fn adler32(data: String) -> UInt32 {
    let mut s1 = 1;
    let mut s2 = 0;
    let mod_val = 65521;
    let n = rt::str_len(data);
    let mut i = 0;
    while i < n {
        s1 = (s1 + rt::str_byte_at(data, i)) % mod_val;
        s2 = (s2 + s1) % mod_val;
        i = i + 1;
    }
    rt::u32_or(rt::u32_shl(rt::u32_of_int(s2), 16), rt::u32_of_int(s1))
}
