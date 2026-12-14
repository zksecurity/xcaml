/// Standard library `std::convert` — safe numeric conversions.

pub fn int_to_int64(n: Int) -> Int64 { rt::conv_int_to_int64(n) }
pub fn int64_to_int(n: Int64) -> Option<Int> { rt::conv_int64_to_int(n) }
pub fn int_to_uint32(n: Int) -> Option<UInt32> { rt::conv_int_to_uint32(n) }
pub fn uint32_to_int(n: UInt32) -> Int { rt::conv_uint32_to_int(n) }
pub fn int_to_uint64(n: Int) -> Option<UInt64> { rt::conv_int_to_uint64(n) }
pub fn uint64_to_int(n: UInt64) -> Option<Int> { rt::conv_uint64_to_int(n) }
pub fn int_to_float(n: Int) -> Float { rt::conv_int_to_float(n) }
pub fn float_to_int(f: Float) -> Int { rt::conv_float_to_int(f) }
