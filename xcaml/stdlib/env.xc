/// Standard library `std::env` — process arguments, environment variables, and paths.

pub fn args() -> List<String> { rt::env_args() }
pub fn get(key: String) -> Option<String> { rt::env_get(key) }

pub fn get_or(key: String, default: String) -> String {
    match get(key) {
        Some(v) => v,
        None => default,
    }
}

pub fn cwd() -> Result<String, String> { rt::env_cwd() }
pub fn home_dir() -> Option<String> { get("HOME") }
pub fn temp_dir() -> String { rt::env_temp_dir() }
pub fn os_name() -> String { rt::env_os_name() }
