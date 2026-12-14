/// Standard library `std::net` — TCP sockets & pure-XCaml HTTP/1.1 helper.
use std::string;

pub type TcpStream = rt::TcpStream;
pub type TcpListener = rt::TcpListener;

pub type BoundListener = {
    listener: TcpListener,
    port: Int,
};

pub fn tcp_connect(host: String, port: Int) -> Result<TcpStream, String> {
    rt::net_tcp_connect(host, port)
}

pub fn tcp_listen(host: String, port: Int) -> Result<BoundListener, String> {
    match rt::net_tcp_listen(host, port) {
        Ok((listener, bound_port)) => Ok({ listener: listener, port: bound_port }),
        Err(e) => Err(e),
    }
}

pub fn tcp_accept(listener: TcpListener) -> Result<TcpStream, String> {
    rt::net_tcp_accept(listener)
}

pub fn tcp_write(stream: TcpStream, data: String) -> Result<Int, String> {
    rt::net_tcp_write(stream, data)
}

pub fn tcp_read(stream: TcpStream, max_bytes: Int) -> Result<String, String> {
    rt::net_tcp_read(stream, max_bytes)
}

pub fn tcp_read_all(stream: TcpStream) -> Result<String, String> {
    let buf = rt::buf_new(1024);
    let mut done = false;
    let mut err_msg = "";
    while !done && err_msg == "" {
        match tcp_read(stream, 4096) {
            Ok(chunk) =>
                if string::is_empty(chunk) {
                    done = true;
                } else {
                    rt::buf_push_str(buf, chunk);
                },
            Err(e) => { err_msg = e; },
        }
    }
    if err_msg != "" { Err(err_msg) } else { Ok(rt::buf_contents(buf)) }
}

pub fn tcp_close(stream: TcpStream) -> Unit {
    rt::net_tcp_close(stream)
}

pub fn tcp_close_listener(listener: TcpListener) -> Unit {
    rt::net_tcp_close(listener)
}

/// Minimal pure-XCaml HTTP/1.1 GET over TCP (no TLS).
pub fn http_get(host: String, port: Int, path: String) -> Result<String, String> {
    match tcp_connect(host, port) {
        Err(e) => Err(e),
        Ok(conn) => {
            let req = "GET " ++ path ++ " HTTP/1.1\r\nHost: " ++ host ++ "\r\nConnection: close\r\n\r\n";
            let res =
                match tcp_write(conn, req) {
                    Err(e) => Err(e),
                    Ok(_) => tcp_read_all(conn),
                };
            tcp_close(conn);
            res
        },
    }
}
