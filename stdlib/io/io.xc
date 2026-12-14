/// Standard library `std::io` — console input/output.

pub fn println(s: String) -> Unit { rt::io_println(s) }
pub fn print(s: String) -> Unit { rt::io_print(s) }
pub fn eprintln(s: String) -> Unit { rt::io_eprintln(s) }
pub fn read_line() -> Option<String> { rt::io_read_line() }
