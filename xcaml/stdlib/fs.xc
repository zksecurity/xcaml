/// Standard library `std::fs` — Go `os`-style filesystem API with explicit Results.

pub fn exists(path: String) -> Bool { rt::fs_exists(path) }
pub fn is_dir(path: String) -> Bool { rt::fs_is_dir(path) }
pub fn read_to_string(path: String) -> Result<String, String> { rt::fs_read_to_string(path) }
pub fn write_string(path: String, content: String) -> Result<Unit, String> { rt::fs_write_string(path, content) }
pub fn append_string(path: String, content: String) -> Result<Unit, String> { rt::fs_append_string(path, content) }
pub fn list_dir(path: String) -> Result<List<String>, String> { rt::fs_list_dir(path) }
pub fn mkdir_all(path: String) -> Result<Unit, String> { rt::fs_mkdir_all(path) }
pub fn remove_file(path: String) -> Result<Unit, String> { rt::fs_remove_file(path) }

pub fn copy_file(src: String, dst: String) -> Result<Unit, String> {
    match read_to_string(src) {
        Err(e) => Err(e),
        Ok(data) => write_string(dst, data),
    }
}
