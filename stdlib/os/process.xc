/// Standard library `std::process` — Go `os/exec`-style command execution.

pub type Output = {
    exit_code: Int,
    stdout: String,
};

pub fn run(command: String) -> Int { rt::proc_run(command) }

pub fn capture(command: String) -> Result<Output, String> {
    match rt::proc_capture(command) {
        Ok((code, out)) => Ok({ exit_code: code, stdout: out }),
        Err(e) => Err(e),
    }
}

pub fn exit<T>(code: Int) -> T { rt::proc_exit(code) }
