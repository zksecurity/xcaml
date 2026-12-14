/// Standard library `std::time` (`std::os::time`) — wall clock, elapsed timing,
/// sleep, Duration helpers, and UTC RFC 3339 calendar `DateTime`.

pub fn now_unix_secs() -> Int { rt::time_unix_secs() }
pub fn now_unix_millis() -> Int { rt::time_unix_millis() }
pub fn monotonic_ms() -> Int { rt::time_monotonic_ms() }
pub fn sleep_ms(ms: Int) -> Unit { rt::time_sleep_ms(ms) }

pub fn elapsed_ms(start_ms: Int) -> Int {
    monotonic_ms() - start_ms
}

// =========================================================================
// Duration helpers (milliseconds)
// =========================================================================

pub type Duration = Int;

pub fn from_millis(ms: Int) -> Int { ms }
pub fn from_secs(s: Int) -> Int { s * 1000 }
pub fn from_mins(m: Int) -> Int { m * 60000 }
pub fn from_hours(h: Int) -> Int { h * 3600000 }

// =========================================================================
// Calendar UTC DateTime & RFC 3339 formatting / parsing
// =========================================================================

pub type DateTime = {
    year: Int,
    month: Int,
    day: Int,
    hour: Int,
    minute: Int,
    second: Int,
};

fn floor_div(a: Int, b: Int) -> Int {
    let q = a / b;
    let r = a % b;
    if r < 0 { q - 1 } else { q }
}

fn floor_mod(a: Int, b: Int) -> Int {
    let r = a % b;
    if r < 0 { r + b } else { r }
}

/// Return `true` if `year` is a Gregorian leap year.
pub fn is_leap_year(year: Int) -> Bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

fn days_in_month(year: Int, month: Int) -> Int {
    match month {
        1 => 31,
        2 => if is_leap_year(year) { 29 } else { 28 },
        3 => 31,
        4 => 30,
        5 => 31,
        6 => 30,
        7 => 31,
        8 => 31,
        9 => 30,
        10 => 31,
        11 => 30,
        12 => 31,
        _ => 0,
    }
}

/// Convert a Unix timestamp (seconds since `1970-01-01T00:00:00Z`) to UTC `DateTime`
/// using Howard Hinnant's exact civil-from-days algorithm.
pub fn from_unix_secs(secs: Int) -> DateTime {
    let days = floor_div(secs, 86400);
    let secs_of_day = floor_mod(secs, 86400);
    let hour = secs_of_day / 3600;
    let rem_after_hour = secs_of_day % 3600;
    let minute = rem_after_hour / 60;
    let second = rem_after_hour % 60;

    let z = days + 719468;
    let era = floor_div(z, 146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = if m <= 2 { y + 1 } else { y };
    {
        year: year,
        month: m,
        day: d,
        hour: hour,
        minute: minute,
        second: second,
    }
}

/// Convert a UTC `DateTime` to Unix timestamp seconds since `1970-01-01T00:00:00Z`
/// using Howard Hinnant's exact days-from-civil algorithm.
pub fn to_unix_secs(dt: DateTime) -> Int {
    let y = if dt.month <= 2 { dt.year - 1 } else { dt.year };
    let era = floor_div(y, 400);
    let yoe = y - era * 400;
    let mp = if dt.month > 2 { dt.month - 3 } else { dt.month + 9 };
    let doy = (153 * mp + 2) / 5 + dt.day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146097 + doe - 719468;
    days * 86400 + dt.hour * 3600 + dt.minute * 60 + dt.second
}

fn pad_zero(n: Int, width: Int) -> String {
    let s = int_to_string(n);
    let diff = width - rt::str_len(s);
    if diff <= 0 { s } else { rt::str_make(diff, '0') ++ s }
}

/// Format a UTC `DateTime` as an RFC 3339 timestamp (e.g. `"2026-12-14T19:54:16Z"`).
pub fn format_rfc3339(dt: DateTime) -> String {
    pad_zero(dt.year, 4)
        ++ "-" ++ pad_zero(dt.month, 2)
        ++ "-" ++ pad_zero(dt.day, 2)
        ++ "T" ++ pad_zero(dt.hour, 2)
        ++ ":" ++ pad_zero(dt.minute, 2)
        ++ ":" ++ pad_zero(dt.second, 2)
        ++ "Z"
}

fn is_ascii_digit(c: Char) -> Bool {
    let code = rt::char_code(c);
    code >= 48 && code <= 57
}

fn parse_digits(s: String, start: Int, count: Int) -> Option<Int> {
    let mut i = 0;
    let mut acc = 0;
    let mut ok = true;
    while i < count && ok {
        let code = rt::char_code(rt::str_get(s, start + i));
        if code >= 48 && code <= 57 {
            acc = acc * 10 + (code - 48);
            i = i + 1;
        } else {
            ok = false;
        }
    }
    if ok { Some(acc) } else { None }
}

/// Parse an RFC 3339 UTC timestamp (`"YYYY-MM-DDTHH:MM:SSZ"`, with optional
/// fractional seconds or `±HH:MM` offset normalized to UTC) and validate all fields.
pub fn parse_rfc3339(s: String) -> Result<DateTime, String> {
    let n = rt::str_len(s);
    if n < 20 {
        Err("invalid RFC 3339 timestamp: too short")
    } else {
        let tsep = rt::str_get(s, 10);
        if rt::str_get(s, 4) != '-'
            || rt::str_get(s, 7) != '-'
            || (tsep != 'T' && tsep != 't')
            || rt::str_get(s, 13) != ':'
            || rt::str_get(s, 16) != ':'
        {
            Err("invalid RFC 3339 timestamp: expected YYYY-MM-DDTHH:MM:SSZ")
        } else {
            match (
                parse_digits(s, 0, 4),
                parse_digits(s, 5, 2),
                parse_digits(s, 8, 2),
                parse_digits(s, 11, 2),
                parse_digits(s, 14, 2),
                parse_digits(s, 17, 2),
            ) {
                (Some(year), Some(month), Some(day), Some(hour), Some(minute), Some(second)) => {
                    if month < 1 || month > 12 {
                        Err("invalid RFC 3339 month: expected 01..12")
                    } else if day < 1 || day > days_in_month(year, month) {
                        Err("invalid RFC 3339 day for year/month")
                    } else if hour < 0 || hour > 23 {
                        Err("invalid RFC 3339 hour: expected 00..23")
                    } else if minute < 0 || minute > 59 {
                        Err("invalid RFC 3339 minute: expected 00..59")
                    } else if second < 0 || second > 59 {
                        Err("invalid RFC 3339 second: expected 00..59")
                    } else {
                        let mut idx = 19;
                        let mut frac_ok = true;
                        if idx < n && rt::str_get(s, idx) == '.' {
                            idx = idx + 1;
                            let frac_start = idx;
                            while idx < n && is_ascii_digit(rt::str_get(s, idx)) {
                                idx = idx + 1;
                            }
                            if idx == frac_start {
                                frac_ok = false;
                            }
                        }
                        if !frac_ok {
                            Err("invalid RFC 3339 fractional seconds")
                        } else if idx >= n {
                            Err("invalid RFC 3339 timestamp: missing timezone designator")
                        } else {
                            let tz = rt::str_get(s, idx);
                            let base_dt = {
                                year: year,
                                month: month,
                                day: day,
                                hour: hour,
                                minute: minute,
                                second: second,
                            };
                            if (tz == 'Z' || tz == 'z') && idx + 1 == n {
                                Ok(base_dt)
                            } else if (tz == '+' || tz == '-')
                                && idx + 6 == n
                                && rt::str_get(s, idx + 3) == ':'
                            {
                                match (parse_digits(s, idx + 1, 2), parse_digits(s, idx + 4, 2)) {
                                    (Some(oh), Some(om)) => {
                                        if oh > 23 || om > 59 {
                                            Err("invalid RFC 3339 timezone offset")
                                        } else {
                                            let off_secs =
                                                (oh * 3600 + om * 60) * (if tz == '+' { 1 } else { -1 });
                                            if off_secs == 0 {
                                                Ok(base_dt)
                                            } else {
                                                Ok(from_unix_secs(to_unix_secs(base_dt) - off_secs))
                                            }
                                        }
                                    },
                                    _ => Err("invalid RFC 3339 timezone offset digits"),
                                }
                            } else {
                                Err("invalid RFC 3339 timezone suffix")
                            }
                        }
                    }
                },
                _ => Err("invalid RFC 3339 timestamp: expected ASCII digits"),
            }
        }
    }
}
