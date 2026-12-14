/// Standard library `std::crypto::x509` — X.509 v3 certificate parser
/// (Go `crypto/x509`-inspired), built on `std::encoding::asn1` and `std::encoding::pem`.
use std::encoding::asn1;
use std::encoding::codec;
use std::encoding::pem;
use std::list;
use std::string;

pub type Certificate = {
    version: Int,
    serial_hex: String,
    sig_alg_oid: String,
    issuer: List<(String, String)>,
    subject: List<(String, String)>,
    not_before: String,
    not_after: String,
    pubkey_alg_oid: String,
    pubkey_bytes: String,
    is_ca: Bool,
};

/// Maps common X.509, PKIX, and cryptographic OIDs to human-readable short names.
pub fn oid_name(oid: String) -> String {
    match oid {
        // X.520 Distinguished Name attributes
        "2.5.4.3" => "CN",
        "2.5.4.5" => "SERIALNUMBER",
        "2.5.4.6" => "C",
        "2.5.4.7" => "L",
        "2.5.4.8" => "ST",
        "2.5.4.9" => "STREET",
        "2.5.4.10" => "O",
        "2.5.4.11" => "OU",
        "1.2.840.113549.1.9.1" => "emailAddress",
        "0.9.2342.19200300.100.1.25" => "DC",
        // Signature & Public Key algorithms
        "1.2.840.113549.1.1.1" => "RSA",
        "1.2.840.113549.1.1.5" => "SHA1-RSA",
        "1.2.840.113549.1.1.10" => "RSASSA-PSS",
        "1.2.840.113549.1.1.11" => "SHA256-RSA",
        "1.2.840.113549.1.1.12" => "SHA384-RSA",
        "1.2.840.113549.1.1.13" => "SHA512-RSA",
        "1.2.840.10045.2.1" => "EC",
        "1.2.840.10045.4.3.2" => "ECDSA-SHA256",
        "1.2.840.10045.4.3.3" => "ECDSA-SHA384",
        "1.2.840.10045.4.3.4" => "ECDSA-SHA512",
        "1.2.840.10045.3.1.7" => "P-256",
        "1.3.132.0.34" => "P-384",
        "1.3.132.0.35" => "P-521",
        "1.3.101.110" => "X25519",
        "1.3.101.112" => "Ed25519",
        "1.3.101.113" => "Ed448",
        // Common X.509 v3 extensions
        "2.5.29.14" => "subjectKeyIdentifier",
        "2.5.29.15" => "keyUsage",
        "2.5.29.17" => "subjectAltName",
        "2.5.29.19" => "basicConstraints",
        "2.5.29.35" => "authorityKeyIdentifier",
        "2.5.29.37" => "extKeyUsage",
        _ => oid,
    }
}

fn decode_uint_bytes(raw: String) -> Int {
    let n = string::length(raw);
    let mut i = 0;
    let mut acc = 0;
    while i < n {
        acc = rt::bit_or(rt::bit_shl(acc, 8), rt::str_byte_at(raw, i));
        i = i + 1;
    }
    acc
}

fn format_serial_hex(raw: String) -> String {
    let n = string::length(raw);
    let mut start = 0;
    while start + 1 < n && rt::str_byte_at(raw, start) == 0 {
        start = start + 1;
    }
    let trimmed = if start < n { rt::str_sub(raw, start, n - start) } else { raw };
    codec::hex_encode(trimmed)
}

fn parse_alg_oid(val: asn1::DerValue) -> Result<String, String> {
    match val {
        asn1::DerSequence([asn1::DerOid(oid), .._]) => Ok(oid),
        _ => Err("expected AlgorithmIdentifier SEQUENCE starting with OID"),
    }
}

fn extract_der_string(val: asn1::DerValue) -> Option<String> {
    match val {
        asn1::DerUtf8(s) => Some(s),
        asn1::DerPrintable(s) => Some(s),
        asn1::DerIA5(s) => Some(s),
        asn1::DerOctetString(s) => Some(s),
        asn1::DerRaw(_, s) => Some(s),
        _ => None,
    }
}

fn parse_rdn_name(val: asn1::DerValue) -> Result<List<(String, String)>, String> {
    match val {
        asn1::DerSequence(rdns) => {
            let mut out_rev: List<(String, String)> = [];
            let mut err_msg = "";
            list::for_each(rdns, (rdn) => {
                if err_msg == "" {
                    match rdn {
                        asn1::DerSet(atvs) => {
                            list::for_each(atvs, (atv) => {
                                if err_msg == "" {
                                    match atv {
                                        asn1::DerSequence([asn1::DerOid(oid), attr_val]) =>
                                            match extract_der_string(attr_val) {
                                                Some(s) => {
                                                    out_rev = list::cons((oid_name(oid), s), out_rev);
                                                },
                                                None => {
                                                    err_msg = "unsupported RDN attribute value type";
                                                },
                                            },
                                        _ => {
                                            err_msg = "malformed AttributeTypeAndValue in RDN";
                                        },
                                    }
                                }
                            });
                        },
                        _ => {
                            err_msg = "expected SET in Name RDNSequence";
                        },
                    }
                }
            });
            if err_msg != "" { Err(err_msg) } else { Ok(list::rev(out_rev)) }
        },
        _ => Err("expected SEQUENCE for X.509 Name"),
    }
}

fn extract_time(val: asn1::DerValue) -> Result<String, String> {
    match val {
        asn1::DerUtcTime(s) => Ok(s),
        asn1::DerGenTime(s) => Ok(s),
        _ => Err("expected UTCTime or GeneralizedTime in Validity"),
    }
}

fn parse_validity(val: asn1::DerValue) -> Result<(String, String), String> {
    match val {
        asn1::DerSequence([nb, na]) =>
            match extract_time(nb) {
                Err(e) => Err(e),
                Ok(nb_s) =>
                    match extract_time(na) {
                        Err(e) => Err(e),
                        Ok(na_s) => Ok((nb_s, na_s)),
                    },
            },
        _ => Err("expected 2-element Validity SEQUENCE"),
    }
}

fn parse_spki(val: asn1::DerValue) -> Result<(String, String), String> {
    match val {
        asn1::DerSequence([alg, asn1::DerBitString(_, pk_bytes)]) =>
            match parse_alg_oid(alg) {
                Err(e) => Err(e),
                Ok(pk_oid) => Ok((pk_oid, pk_bytes)),
            },
        _ => Err("expected SubjectPublicKeyInfo SEQUENCE"),
    }
}

fn parse_basic_constraints_ca(extn_val: String) -> Result<Bool, String> {
    match asn1::decode(extn_val) {
        Err(e) => Err("invalid BasicConstraints extension: " ++ e),
        Ok(asn1::DerSequence(items)) =>
            match items {
                [asn1::DerBool(is_ca), .._] => Ok(is_ca),
                _ => Ok(false),
            },
        Ok(_) => Err("BasicConstraints extension must be a SEQUENCE"),
    }
}

fn parse_extensions_is_ca(exts_der: String) -> Result<Bool, String> {
    match asn1::decode(exts_der) {
        Err(e) => Err("invalid X.509 extensions: " ++ e),
        Ok(asn1::DerSequence(exts)) => {
            let mut is_ca = false;
            let mut err_msg = "";
            list::for_each(exts, (ext) => {
                if err_msg == "" {
                    match ext {
                        asn1::DerSequence([asn1::DerOid(oid), asn1::DerBool(_), asn1::DerOctetString(val)]) => {
                            if oid == "2.5.29.19" {
                                match parse_basic_constraints_ca(val) {
                                    Ok(b) => { is_ca = b; },
                                    Err(e) => { err_msg = e; },
                                }
                            }
                        },
                        asn1::DerSequence([asn1::DerOid(oid), asn1::DerOctetString(val)]) => {
                            if oid == "2.5.29.19" {
                                match parse_basic_constraints_ca(val) {
                                    Ok(b) => { is_ca = b; },
                                    Err(e) => { err_msg = e; },
                                }
                            }
                        },
                        _ => (),
                    }
                }
            });
            if err_msg != "" { Err(err_msg) } else { Ok(is_ca) }
        },
        Ok(_) => Err("X.509 extensions must be a SEQUENCE"),
    }
}

fn find_extensions_ca(tail: List<asn1::DerValue>) -> Result<Bool, String> {
    match tail {
        [] => Ok(false),
        [asn1::DerContext(3, true, exts_der), .._] => parse_extensions_is_ca(exts_der),
        [_, ..rest] => find_extensions_ca(rest),
    }
}

/// Parses a DER-encoded X.509 certificate.
pub fn parse_der(der: String) -> Result<Certificate, String> {
    match asn1::decode(der) {
        Err(e) => Err("ASN.1 decode error: " ++ e),
        Ok(asn1::DerSequence([asn1::DerSequence(tbs), .._])) => {
            let ver_and_rest = match tbs {
                [asn1::DerContext(0, true, ver_der), ..rest] =>
                    match asn1::decode(ver_der) {
                        Ok(asn1::DerInt(vbytes)) => Ok((decode_uint_bytes(vbytes) + 1, rest)),
                        Ok(_) => Err("X.509 version must be an INTEGER"),
                        Err(e) => Err("invalid X.509 version: " ++ e),
                    },
                _ => Ok((1, tbs)),
            };
            match ver_and_rest {
                Err(e) => Err(e),
                Ok((version, fields)) =>
                    match fields {
                        [asn1::DerInt(serial_raw), sig_alg, issuer_val, validity_val, subject_val, spki_val, ..rest] =>
                            match parse_alg_oid(sig_alg) {
                                Err(e) => Err(e),
                                Ok(sig_alg_oid) =>
                                    match parse_rdn_name(issuer_val) {
                                        Err(e) => Err(e),
                                        Ok(issuer) =>
                                            match parse_validity(validity_val) {
                                                Err(e) => Err(e),
                                                Ok((not_before, not_after)) =>
                                                    match parse_rdn_name(subject_val) {
                                                        Err(e) => Err(e),
                                                        Ok(subject) =>
                                                            match parse_spki(spki_val) {
                                                                Err(e) => Err(e),
                                                                Ok((pubkey_alg_oid, pubkey_bytes)) =>
                                                                    match find_extensions_ca(rest) {
                                                                        Err(e) => Err(e),
                                                                        Ok(is_ca) => Ok({
                                                                            version: version,
                                                                            serial_hex: format_serial_hex(serial_raw),
                                                                            sig_alg_oid: sig_alg_oid,
                                                                            issuer: issuer,
                                                                            subject: subject,
                                                                            not_before: not_before,
                                                                            not_after: not_after,
                                                                            pubkey_alg_oid: pubkey_alg_oid,
                                                                            pubkey_bytes: pubkey_bytes,
                                                                            is_ca: is_ca,
                                                                        }),
                                                                    },
                                                            },
                                                    },
                                            },
                                    },
                            },
                        _ => Err("TBSCertificate missing required fields"),
                    },
            }
        },
        Ok(_) => Err("expected X.509 Certificate SEQUENCE"),
    }
}

/// Parses a PEM-encoded X.509 certificate (`-----BEGIN CERTIFICATE-----`).
pub fn parse_pem(pem_text: String) -> Result<Certificate, String> {
    match pem::decode(pem_text) {
        Err(e) => Err("PEM decode error: " ++ e),
        Ok((blk, _)) =>
            if blk.block_type == "CERTIFICATE"
                || blk.block_type == "X509 CERTIFICATE"
                || blk.block_type == "TRUSTED CERTIFICATE"
            {
                parse_der(blk.bytes)
            } else {
                Err("unexpected PEM block type: " ++ blk.block_type)
            },
    }
}

/// Returns the Common Name (`CN`) from the certificate's subject, if present.
pub fn subject_cn(cert: Certificate) -> Option<String> {
    match list::find(cert.subject, (kv) => {
        let (k, _) = kv;
        k == "CN" || k == "2.5.4.3"
    }) {
        Some((_, v)) => Some(v),
        None => None,
    }
}
