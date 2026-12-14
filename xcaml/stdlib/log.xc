// std::log — Structured logging in pure XCaml (Go `log` + `log/slog`)

use std::fmt;
use std::list;

pub type Level =
    | Debug
    | Info
    | Warn
    | Error;

pub type Logger = {
    prefix: String,
    mut min_level: Level,
};

fn level_rank(lvl: Level) -> Int {
    match lvl {
        Debug => 0,
        Info => 1,
        Warn => 2,
        Error => 3,
    }
}

pub fn level_name(lvl: Level) -> String {
    match lvl {
        Debug => "DEBUG",
        Info => "INFO",
        Warn => "WARN",
        Error => "ERROR",
    }
}

/// Create a structured logger with prefix and minimum level.
pub fn new_logger(prefix: String, min_level: Level) -> Logger {
    { prefix: prefix, min_level: min_level }
}

/// Update a logger's minimum log level at runtime.
pub fn set_level(logger: Logger, min_level: Level) -> Unit {
    logger.min_level = min_level;
}

/// Format a structured log line (`[ts] LEVEL [prefix] msg k1=v1 k2=v2`).
pub fn format_entry(prefix: String, lvl: Level, msg: String, fields: List<(String, String)>) -> String {
    let buf = rt::buf_new(96);
    rt::buf_push_str(buf, "level=" ++ level_name(lvl));
    if rt::str_len(prefix) > 0 {
        rt::buf_push_str(buf, " logger=" ++ prefix);
    }
    rt::buf_push_str(buf, " msg=" ++ fmt::quote(msg));
    list::for_each(fields, (kv) => {
        let (k, v) = kv;
        rt::buf_push_str(buf, " " ++ k ++ "=" ++ fmt::quote(v));
    });
    rt::buf_contents(buf)
}

/// Emit a structured log entry to stderr if `lvl >= logger.min_level`.
pub fn log_fields(logger: Logger, lvl: Level, msg: String, fields: List<(String, String)>) -> Unit {
    if level_rank(lvl) >= level_rank(logger.min_level) {
        let ts = int_to_string(rt::time_unix_secs());
        let line = "ts=" ++ ts ++ " " ++ format_entry(logger.prefix, lvl, msg, fields);
        rt::io_eprintln(line);
    }
}

pub fn debug(logger: Logger, msg: String) -> Unit { log_fields(logger, Debug, msg, []) }
pub fn info(logger: Logger, msg: String) -> Unit { log_fields(logger, Info, msg, []) }
pub fn warn(logger: Logger, msg: String) -> Unit { log_fields(logger, Warn, msg, []) }
pub fn error(logger: Logger, msg: String) -> Unit { log_fields(logger, Error, msg, []) }
