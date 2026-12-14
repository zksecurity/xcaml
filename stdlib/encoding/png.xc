/// Standard library `std::encoding::png` — Go `image/png`-style RGBA PNG
/// encoder and decoder in pure XCaml (RFC 2083 / ISO 15948).
///
/// Built directly on `std::compress`, `std::crypto::hash`, and `std::encoding::bytes`.

use std::compress::compress;
use std::crypto::hash;
use std::encoding::bytes;

/// An RGBA image buffer storing `width * height * 4` raw bytes in row-major order
/// (`[R, G, B, A]` per pixel, 8 bits per channel).
pub type Image = {
    width: Int,
    height: Int,
    pixels: String,
};

/// Creates a solid-color RGBA image of dimensions `width x height`.
pub fn new_rgba(width: Int, height: Int, r: Int, g: Int, b: Int, a: Int) -> Image {
    let w = max(0, width);
    let h = max(0, height);
    let count = w * h;
    let buf = rt::buf_new(count * 4);
    let rb = rt::bit_and(r, 255);
    let gb = rt::bit_and(g, 255);
    let bb = rt::bit_and(b, 255);
    let ab = rt::bit_and(a, 255);
    let mut i = 0;
    while i < count {
        rt::buf_push_byte(buf, rb);
        rt::buf_push_byte(buf, gb);
        rt::buf_push_byte(buf, bb);
        rt::buf_push_byte(buf, ab);
        i = i + 1;
    }
    { width: w, height: h, pixels: rt::buf_contents(buf) }
}

/// Returns the `(r, g, b, a)` byte values (0..255) at pixel `(x, y)`,
/// or `None` if out of bounds.
pub fn get_pixel(img: Image, x: Int, y: Int) -> Option<(Int, Int, Int, Int)> {
    if x < 0 || y < 0 || x >= img.width || y >= img.height {
        None
    } else {
        let off = (y * img.width + x) * 4;
        if off + 4 > rt::str_len(img.pixels) {
            None
        } else {
            let r = rt::str_byte_at(img.pixels, off);
            let g = rt::str_byte_at(img.pixels, off + 1);
            let b = rt::str_byte_at(img.pixels, off + 2);
            let a = rt::str_byte_at(img.pixels, off + 3);
            Some((r, g, b, a))
        }
    }
}

// =========================================================================
// PNG Chunk Encoding & Signature Helpers
// =========================================================================

fn png_signature() -> String {
    let buf = rt::buf_new(8);
    rt::buf_push_byte(buf, 137);
    rt::buf_push_byte(buf, 80);
    rt::buf_push_byte(buf, 78);
    rt::buf_push_byte(buf, 71);
    rt::buf_push_byte(buf, 13);
    rt::buf_push_byte(buf, 10);
    rt::buf_push_byte(buf, 26);
    rt::buf_push_byte(buf, 10);
    rt::buf_contents(buf)
}

fn write_chunk(buf: rt::Buffer, chunk_type: String, data: String) -> Unit {
    let data_len = rt::str_len(data);
    rt::buf_push_str(buf, bytes::put_u32_be(rt::u32_of_int(data_len)));
    rt::buf_push_str(buf, chunk_type);
    rt::buf_push_str(buf, data);
    let crc = hash::crc32_ieee(chunk_type ++ data);
    rt::buf_push_str(buf, bytes::put_u32_be(crc));
}

/// Encodes an RGBA `Image` into a valid PNG binary byte string
/// (`\x89PNG\r\n\x1a\n` signature, `IHDR` color_type=6 bit_depth=8,
/// filter-0 scanlines compressed via ZLIB into `IDAT`, and `IEND`).
pub fn encode(img: Image) -> Result<String, String> {
    if img.width <= 0 || img.height <= 0 {
        Err("png::encode: image dimensions must be positive")
    } else if rt::str_len(img.pixels) != img.width * img.height * 4 {
        Err("png::encode: pixel buffer length does not match width * height * 4")
    } else {
        // Build IHDR payload (13 bytes)
        let ihdr = rt::buf_new(13);
        rt::buf_push_str(ihdr, bytes::put_u32_be(rt::u32_of_int(img.width)));
        rt::buf_push_str(ihdr, bytes::put_u32_be(rt::u32_of_int(img.height)));
        rt::buf_push_byte(ihdr, 8); // bit_depth = 8
        rt::buf_push_byte(ihdr, 6); // color_type = 6 (RGBA)
        rt::buf_push_byte(ihdr, 0); // compression_method = 0 (DEFLATE)
        rt::buf_push_byte(ihdr, 0); // filter_method = 0
        rt::buf_push_byte(ihdr, 0); // interlace_method = 0 (none)

        // Build filtered scanlines (filter byte 0 = None per row)
        let stride = img.width * 4;
        let raw_buf = rt::buf_new(img.height * (1 + stride));
        let mut y = 0;
        while y < img.height {
            rt::buf_push_byte(raw_buf, 0);
            rt::buf_push_str(raw_buf, rt::str_sub(img.pixels, y * stride, stride));
            y = y + 1;
        }
        let compressed = compress::zlib_compress(rt::buf_contents(raw_buf));

        // Assemble full PNG stream
        let out = rt::buf_new(8 + 25 + 12 + rt::str_len(compressed) + 12);
        rt::buf_push_str(out, png_signature());
        write_chunk(out, "IHDR", rt::buf_contents(ihdr));
        write_chunk(out, "IDAT", compressed);
        write_chunk(out, "IEND", "");
        Ok(rt::buf_contents(out))
    }
}

// =========================================================================
// PNG Decoding & Scanline Unfiltering (Types 0..4, Color Types 2 RGB & 6 RGBA)
// =========================================================================

fn paeth_predictor(a: Int, b: Int, c: Int) -> Int {
    let p = a + b - c;
    let pa = abs(p - a);
    let pb = abs(p - b);
    let pc = abs(p - c);
    if pa <= pb && pa <= pc {
        a
    } else if pb <= pc {
        b
    } else {
        c
    }
}

fn unfilter_scanlines(
    decompressed: String,
    width: Int,
    height: Int,
    color_type: Int,
) -> Result<String, String> {
    let bpp = if color_type == 6 { 4 } else { 3 };
    let stride = width * bpp;
    let expected_len = height * (1 + stride);
    if rt::str_len(decompressed) != expected_len {
        Err("png::decode: decompressed scanline length mismatch")
    } else {
        let out = rt::buf_new(width * height * 4);
        let mut prev = rt::arr_make(stride, 0);
        let mut curr = rt::arr_make(stride, 0);
        let mut y = 0;
        let mut err = "";

        while y < height && err == "" {
            let row_start = y * (1 + stride);
            let ftype = rt::str_byte_at(decompressed, row_start);
            if ftype < 0 || ftype > 4 {
                err = "png::decode: invalid scanline filter type: " ++ int_to_string(ftype);
            } else {
                let mut x = 0;
                while x < stride {
                    let raw_b = rt::str_byte_at(decompressed, row_start + 1 + x);
                    let a: Int = if x >= bpp { rt::arr_get(curr, x - bpp) } else { 0 };
                    let b: Int = rt::arr_get(prev, x);
                    let c: Int = if x >= bpp { rt::arr_get(prev, x - bpp) } else { 0 };
                    let recon = if ftype == 0 {
                        raw_b
                    } else if ftype == 1 {
                        rt::bit_and(raw_b + a, 255)
                    } else if ftype == 2 {
                        rt::bit_and(raw_b + b, 255)
                    } else if ftype == 3 {
                        rt::bit_and(raw_b + ((a + b) / 2), 255)
                    } else {
                        rt::bit_and(raw_b + paeth_predictor(a, b, c), 255)
                    };
                    rt::arr_set(curr, x, recon);
                    x = x + 1;
                }

                // Emit RGBA bytes for this scanline
                if color_type == 6 {
                    let mut i = 0;
                    while i < stride {
                        let v: Int = rt::arr_get(curr, i);
                        rt::buf_push_byte(out, v);
                        i = i + 1;
                    }
                } else {
                    // color_type == 2 (RGB -> RGBA with opaque alpha 255)
                    let mut px = 0;
                    while px < width {
                        let base = px * 3;
                        let r: Int = rt::arr_get(curr, base);
                        let g: Int = rt::arr_get(curr, base + 1);
                        let b: Int = rt::arr_get(curr, base + 2);
                        rt::buf_push_byte(out, r);
                        rt::buf_push_byte(out, g);
                        rt::buf_push_byte(out, b);
                        rt::buf_push_byte(out, 255);
                        px = px + 1;
                    }
                }

                let tmp = prev;
                prev = curr;
                curr = tmp;
                y = y + 1;
            }
        }

        if err != "" {
            Err(err)
        } else {
            Ok(rt::buf_contents(out))
        }
    }
}

/// Decodes a PNG binary byte string into an RGBA `Image`.
/// Validates the PNG signature, chunk CRCs, `IHDR` metadata, concatenates all
/// `IDAT` chunks, decompresses via ZLIB, unfilters all 5 PNG filter types
/// (`0=None`, `1=Sub`, `2=Up`, `3=Average`, `4=Paeth`), and supports 8-bit
/// RGB (color type 2) and RGBA (color type 6) images.
pub fn decode(raw: String) -> Result<Image, String> {
    let n = rt::str_len(raw);
    if n < 8 || rt::str_sub(raw, 0, 8) != png_signature() {
        Err("png::decode: invalid PNG signature")
    } else {
        let mut pos = 8;
        let mut saw_ihdr = false;
        let mut saw_iend = false;
        let mut width = 0;
        let mut height = 0;
        let mut color_type = 0;
        let idat_buf = rt::buf_new(256);
        let mut err = "";

        while pos < n && !saw_iend && err == "" {
            if pos + 12 > n {
                err = "png::decode: truncated chunk header";
            } else {
                match bytes::get_u32_be(raw, pos) {
                    None => { err = "png::decode: truncated chunk length"; },
                    Some(clen_u32) => {
                        let clen = rt::u32_to_int(clen_u32);
                        if clen < 0 || pos + 12 + clen > n {
                            err = "png::decode: truncated chunk data";
                        } else {
                            let ctype = rt::str_sub(raw, pos + 4, 4);
                            let cdata = rt::str_sub(raw, pos + 8, clen);
                            match bytes::get_u32_be(raw, pos + 8 + clen) {
                                None => { err = "png::decode: missing chunk CRC"; },
                                Some(expected_crc) => {
                                    let actual_crc = hash::crc32_ieee(rt::str_sub(raw, pos + 4, 4 + clen));
                                    if actual_crc != expected_crc {
                                        err = "png::decode: CRC mismatch in chunk " ++ ctype;
                                    } else {
                                        if !saw_ihdr {
                                            if ctype != "IHDR" || clen != 13 {
                                                err = "png::decode: expected valid 13-byte IHDR first";
                                            } else {
                                                match bytes::get_u32_be(cdata, 0) {
                                                    None => { err = "png::decode: invalid IHDR width"; },
                                                    Some(w_u32) => match bytes::get_u32_be(cdata, 4) {
                                                        None => { err = "png::decode: invalid IHDR height"; },
                                                        Some(h_u32) => {
                                                            width = rt::u32_to_int(w_u32);
                                                            height = rt::u32_to_int(h_u32);
                                                            let bit_depth = rt::str_byte_at(cdata, 8);
                                                            color_type = rt::str_byte_at(cdata, 9);
                                                            let compression = rt::str_byte_at(cdata, 10);
                                                            let filter_method = rt::str_byte_at(cdata, 11);
                                                            let interlace = rt::str_byte_at(cdata, 12);
                                                            if width <= 0 || height <= 0 {
                                                                err = "png::decode: invalid image dimensions";
                                                            } else if bit_depth != 8 {
                                                                err = "png::decode: unsupported bit depth (only 8-bit supported)";
                                                            } else if color_type != 2 && color_type != 6 {
                                                                err = "png::decode: unsupported color type (only RGB=2 and RGBA=6 supported)";
                                                            } else if compression != 0 {
                                                                err = "png::decode: unsupported compression method";
                                                            } else if filter_method != 0 {
                                                                err = "png::decode: unsupported filter method";
                                                            } else if interlace != 0 {
                                                                err = "png::decode: interlaced PNG not supported";
                                                            } else {
                                                                saw_ihdr = true;
                                                            }
                                                        },
                                                    },
                                                }
                                            }
                                        } else if ctype == "IDAT" {
                                            rt::buf_push_str(idat_buf, cdata);
                                        } else if ctype == "IEND" {
                                            if clen != 0 {
                                                err = "png::decode: non-empty IEND chunk";
                                            } else {
                                                saw_iend = true;
                                            }
                                        }
                                        pos = pos + 12 + clen;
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
        } else if !saw_ihdr {
            Err("png::decode: missing IHDR chunk")
        } else if !saw_iend {
            Err("png::decode: missing IEND chunk")
        } else {
            match compress::zlib_decompress(rt::buf_contents(idat_buf)) {
                Err(e) => Err("png::decode: zlib decompression failed: " ++ e),
                Ok(decompressed) => match unfilter_scanlines(decompressed, width, height, color_type) {
                    Err(e) => Err(e),
                    Ok(pixels) => Ok({ width: width, height: height, pixels: pixels }),
                },
            }
        }
    }
}
