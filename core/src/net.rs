//! Network transport: Direct TCP, SOCKS5 (RFC 1928/1929), HTTP CONNECT proxy,
//! and exact NSOVTIDOL rolling XOR cipher & packet framing (Class_dl.java / Class_fz.java).

use std::io::{self, BufReader, Read, Write};
use std::net::{Shutdown, SocketAddr, TcpStream, ToSocketAddrs};
use std::sync::mpsc::{self, Receiver, TryRecvError};
use std::thread;
use std::time::{Duration, Instant};

use crate::shared::{ProxyEntry, ProxyKind};

pub const CMD_GET_KEY: i8 = -27;
pub const CMD_EXTENDED_FRAME: i8 = -32;

#[derive(Debug, Clone)]
pub struct NsoMessage {
    pub cmd: i8,
    pub payload: Vec<u8>,
}

/// Rolling XOR cipher matching Class_dl.java / Class_fz.java in NSOVTIDOL.
#[derive(Debug, Clone)]
pub struct NsoCipher {
    key: Vec<u8>,
    cur_r: usize,
    cur_w: usize,
    pub active: bool,
}

impl NsoCipher {
    pub fn new() -> Self {
        Self { key: Vec::new(), cur_r: 0, cur_w: 0, active: false }
    }

    /// Exact key derivation from Class_dl.java: key[i] ^= key[i-1].
    pub fn install_key_from_handshake(&mut self, mut raw_key: Vec<u8>) {
        if raw_key.is_empty() {
            return;
        }
        for i in 0..raw_key.len().saturating_sub(1) {
            raw_key[i + 1] ^= raw_key[i];
        }
        self.key = raw_key;
        self.cur_r = 0;
        self.cur_w = 0;
        self.active = true;
    }

    #[inline]
    pub fn read_byte(&mut self, b: u8) -> u8 {
        if !self.active || self.key.is_empty() {
            return b;
        }
        let out = self.key[self.cur_r] ^ b;
        self.cur_r += 1;
        if self.cur_r >= self.key.len() {
            self.cur_r %= self.key.len();
        }
        out
    }

    #[inline]
    pub fn write_byte(&mut self, b: u8) -> u8 {
        if !self.active || self.key.is_empty() {
            return b;
        }
        let out = self.key[self.cur_w] ^ b;
        self.cur_w += 1;
        if self.cur_w >= self.key.len() {
            self.cur_w %= self.key.len();
        }
        out
    }

    pub fn encode_frame(&mut self, msg: &NsoMessage) -> Vec<u8> {
        let len = msg.payload.len();
        let mut out = Vec::with_capacity(len + 5);
        if self.active {
            out.push(self.write_byte(msg.cmd as u8));
            out.push(self.write_byte(((len >> 8) & 0xFF) as u8));
            out.push(self.write_byte((len & 0xFF) as u8));
            for &b in &msg.payload {
                out.push(self.write_byte(b));
            }
        } else {
            out.push(msg.cmd as u8);
            out.push(((len >> 8) & 0xFF) as u8);
            out.push((len & 0xFF) as u8);
            out.extend_from_slice(&msg.payload);
        }
        out
    }

    pub fn decode_frame<R: Read>(&mut self, reader: &mut R) -> io::Result<NsoMessage> {
        let mut cmd_buf = [0u8; 1];
        reader.read_exact(&mut cmd_buf)?;
        let mut cmd = if self.active { self.read_byte(cmd_buf[0]) as i8 } else { cmd_buf[0] as i8 };

        let size: usize = if self.active {
            if cmd == CMD_EXTENDED_FRAME {
                // Exact Class_fz.java lines 46-49: outer -32 wraps 1-byte inner cmd + 4-byte BIG-ENDIAN length!
                let mut hdr = [0u8; 5];
                reader.read_exact(&mut hdr)?;
                cmd = self.read_byte(hdr[0]) as i8;
                let mut len: u32 = 0;
                for &hb in &hdr[1..5] {
                    len = (len << 8) | (self.read_byte(hb) as u32);
                }
                len as usize
            } else {
                let mut hdr = [0u8; 2];
                reader.read_exact(&mut hdr)?;
                let hi = self.read_byte(hdr[0]) as usize;
                let lo = self.read_byte(hdr[1]) as usize;
                (hi << 8) | lo
            }
        } else {
            let mut hdr = [0u8; 2];
            reader.read_exact(&mut hdr)?;
            ((hdr[0] as usize) << 8) | (hdr[1] as usize)
        };

        if size > 16 * 1024 * 1024 {
            return Err(io::Error::new(io::ErrorKind::InvalidData, format!("Frame too large: {}", size)));
        }

        let mut payload = vec![0u8; size];
        if size > 0 {
            reader.read_exact(&mut payload)?;
            if self.active {
                for b in &mut payload {
                    *b = self.read_byte(*b);
                }
            }
        }
        Ok(NsoMessage { cmd, payload })
    }
}

fn connect_raw_addr(host: &str, port: u16, timeout_ms: u64) -> io::Result<TcpStream> {
    let addr_str = format!("{}:{}", host, port);
    let addrs: Vec<SocketAddr> = addr_str.to_socket_addrs()?.collect();
    if addrs.is_empty() {
        return Err(io::Error::new(io::ErrorKind::AddrNotAvailable, format!("DNS lỗi: {}", host)));
    }
    let timeout = Duration::from_millis(timeout_ms);
    let mut last_err = io::Error::new(io::ErrorKind::NotConnected, "Không thể kết nối");
    for addr in addrs {
        match TcpStream::connect_timeout(&addr, timeout) {
            Ok(s) => {
                let _ = s.set_nodelay(true);
                let _ = s.set_read_timeout(Some(timeout));
                let _ = s.set_write_timeout(Some(timeout));
                return Ok(s);
            }
            Err(e) => last_err = e,
        }
    }
    Err(last_err)
}

fn base64_encode(input: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity((input.len() + 2) / 3 * 4);
    let mut i = 0;
    while i < input.len() {
        let b0 = input[i] as u32;
        let b1 = if i + 1 < input.len() { input[i + 1] as u32 } else { 0 };
        let b2 = if i + 2 < input.len() { input[i + 2] as u32 } else { 0 };
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((n >> 18) & 63) as usize] as char);
        out.push(TABLE[((n >> 12) & 63) as usize] as char);
        out.push(if i + 1 < input.len() { TABLE[((n >> 6) & 63) as usize] as char } else { '=' });
        out.push(if i + 2 < input.len() { TABLE[(n & 63) as usize] as char } else { '=' });
        i += 3;
    }
    out
}

fn connect_via_socks5(proxy: &ProxyEntry, target_host: &str, target_port: u16, timeout_ms: u64) -> io::Result<TcpStream> {
    let mut stream = connect_raw_addr(&proxy.host, proxy.port, timeout_ms)?;
    let has_auth = !proxy.user.is_empty();
    if has_auth {
        stream.write_all(&[0x05, 0x02, 0x00, 0x02])?;
    } else {
        stream.write_all(&[0x05, 0x01, 0x00])?;
    }
    let mut resp = [0u8; 2];
    stream.read_exact(&mut resp)?;
    if resp[0] != 0x05 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "SOCKS5 server trả về phiên bản sai"));
    }
    if resp[1] == 0x02 {
        let u = proxy.user.as_bytes();
        let p = proxy.pass.as_bytes();
        let mut auth = Vec::with_capacity(3 + u.len() + p.len());
        auth.push(0x01);
        auth.push(u.len().min(255) as u8);
        auth.extend_from_slice(&u[..u.len().min(255)]);
        auth.push(p.len().min(255) as u8);
        auth.extend_from_slice(&p[..p.len().min(255)]);
        stream.write_all(&auth)?;
        let mut ar = [0u8; 2];
        stream.read_exact(&mut ar)?;
        if ar[1] != 0x00 {
            return Err(io::Error::new(io::ErrorKind::PermissionDenied, "SOCKS5 sai tài khoản/mật khẩu"));
        }
    } else if resp[1] != 0x00 {
        return Err(io::Error::new(io::ErrorKind::PermissionDenied, format!("SOCKS5 từ chối auth method {}", resp[1])));
    }

    let hb = target_host.as_bytes();
    let mut req = Vec::with_capacity(7 + hb.len());
    req.extend_from_slice(&[0x05, 0x01, 0x00, 0x03, hb.len().min(255) as u8]);
    req.extend_from_slice(&hb[..hb.len().min(255)]);
    req.extend_from_slice(&target_port.to_be_bytes());
    stream.write_all(&req)?;

    let mut hdr = [0u8; 4];
    stream.read_exact(&mut hdr)?;
    if hdr[0] != 0x05 || hdr[1] != 0x00 {
        return Err(io::Error::new(io::ErrorKind::ConnectionRefused, format!("SOCKS5 connect lỗi mã {}", hdr[1])));
    }
    match hdr[3] {
        0x01 => { let mut skip = [0u8; 6]; stream.read_exact(&mut skip)?; }
        0x03 => {
            let mut l = [0u8; 1];
            stream.read_exact(&mut l)?;
            let mut skip = vec![0u8; l[0] as usize + 2];
            stream.read_exact(&mut skip)?;
        }
        0x04 => { let mut skip = [0u8; 18]; stream.read_exact(&mut skip)?; }
        _ => {}
    }
    Ok(stream)
}

fn connect_via_http(proxy: &ProxyEntry, target_host: &str, target_port: u16, timeout_ms: u64) -> io::Result<TcpStream> {
    let mut stream = connect_raw_addr(&proxy.host, proxy.port, timeout_ms)?;
    let mut req = format!(
        "CONNECT {}:{} HTTP/1.1\r\nHost: {}:{}\r\nProxy-Connection: Keep-Alive\r\n",
        target_host, target_port, target_host, target_port
    );
    if !proxy.user.is_empty() {
        let cred = format!("{}:{}", proxy.user, proxy.pass);
        req.push_str(&format!("Proxy-Authorization: Basic {}\r\n", base64_encode(cred.as_bytes())));
    }
    req.push_str("\r\n");
    stream.write_all(req.as_bytes())?;

    let mut buf = Vec::with_capacity(256);
    let mut b = [0u8; 1];
    while buf.len() < 4096 {
        stream.read_exact(&mut b)?;
        buf.push(b[0]);
        if buf.ends_with(b"\r\n\r\n") {
            break;
        }
    }
    let head = String::from_utf8_lossy(&buf);
    let first_line = head.lines().next().unwrap_or("");
    if !first_line.contains(" 200") {
        return Err(io::Error::new(io::ErrorKind::ConnectionRefused, format!("HTTP Proxy lỗi: {}", first_line)));
    }
    Ok(stream)
}

pub fn test_proxy_connection(proxy: &ProxyEntry, target_host: &str, target_port: u16) -> Result<i32, String> {
    let t0 = Instant::now();
    let res = match proxy.kind {
        ProxyKind::Direct => connect_raw_addr(target_host, target_port, 6000),
        ProxyKind::Socks5 => connect_via_socks5(proxy, target_host, target_port, 7000),
        ProxyKind::Http => connect_via_http(proxy, target_host, target_port, 7000),
    };
    match res {
        Ok(_) => Ok(t0.elapsed().as_millis() as i32),
        Err(e) => Err(e.to_string()),
    }
}

pub struct NsoTcpClient {
    stream: TcpStream,
    pub cipher: NsoCipher,
    rx: Receiver<Result<NsoMessage, String>>,
}

impl NsoTcpClient {
    pub fn connect_and_handshake(
        host: &str,
        port: u16,
        proxy: Option<&ProxyEntry>,
        timeout_ms: u64,
    ) -> io::Result<Self> {
        let mut stream = match proxy {
            Some(p) if p.kind == ProxyKind::Socks5 => connect_via_socks5(p, host, port, timeout_ms)?,
            Some(p) if p.kind == ProxyKind::Http => connect_via_http(p, host, port, timeout_ms)?,
            _ => connect_raw_addr(host, port, timeout_ms)?,
        };

        let mut cipher = NsoCipher::new();
        // Send CMD_GET_KEY (-27)
        let req = cipher.encode_frame(&NsoMessage { cmd: CMD_GET_KEY, payload: Vec::new() });
        stream.write_all(&req)?;
        stream.flush()?;

        // Wait for server key response (-27)
        let reply = cipher.decode_frame(&mut stream)?;
        if reply.cmd != CMD_GET_KEY || reply.payload.is_empty() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                format!("Server không trả khóa XOR -27 (nhận cmd={})", reply.cmd),
            ));
        }
        let key_len = reply.payload[0] as usize;
        if reply.payload.len() < 1 + key_len || key_len == 0 {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "Độ dài khóa XOR -27 không hợp lệ"));
        }
        cipher.install_key_from_handshake(reply.payload[1..1 + key_len].to_vec());

        // CRITICAL FIX (exact Class_fz.java architecture):
        // Dedicated blocking reader thread with BufReader so multi-segment 150KB packets
        // (vData / vMap / vSkill / vItem / MAP_INFO) NEVER suffer partial-read timeout corruption!
        let reader_stream = stream.try_clone()?;
        let _ = reader_stream.set_read_timeout(Some(Duration::from_secs(90)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(15)));
        let mut rx_cipher = cipher.clone();
        let (tx, rx) = mpsc::channel();

        thread::spawn(move || {
            let mut br = BufReader::with_capacity(64 * 1024, reader_stream);
            loop {
                match rx_cipher.decode_frame(&mut br) {
                    Ok(msg) => {
                        if tx.send(Ok(msg)).is_err() {
                            break;
                        }
                    }
                    Err(e) => {
                        let _ = tx.send(Err(e.to_string()));
                        break;
                    }
                }
            }
        });

        Ok(Self { stream, cipher, rx })
    }

    pub fn send(&mut self, msg: &NsoMessage) -> io::Result<()> {
        let bytes = self.cipher.encode_frame(msg);
        self.stream.write_all(&bytes)?;
        self.stream.flush()
    }

    pub fn try_recv(&mut self) -> io::Result<Option<NsoMessage>> {
        match self.rx.try_recv() {
            Ok(Ok(m)) => Ok(Some(m)),
            Ok(Err(err)) => Err(io::Error::new(io::ErrorKind::BrokenPipe, err)),
            Err(TryRecvError::Empty) => Ok(None),
            Err(TryRecvError::Disconnected) => {
                Err(io::Error::new(io::ErrorKind::UnexpectedEof, "Server đã đóng kết nối"))
            }
        }
    }

    pub fn shutdown(&self) {
        let _ = self.stream.shutdown(Shutdown::Both);
    }
}

impl Drop for NsoTcpClient {
    fn drop(&mut self) {
        let _ = self.stream.shutdown(Shutdown::Both);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn test_xor_key_derivation_and_roundtrip() {
        let raw = vec![0x12, 0x34, 0x56, 0x78];
        let mut tx = NsoCipher::new();
        let mut rx = NsoCipher::new();
        tx.install_key_from_handshake(raw.clone());
        rx.install_key_from_handshake(raw);

        let orig = NsoMessage { cmd: -29, payload: vec![1, 2, 3, 4, 5, 6] };
        let frame = tx.encode_frame(&orig);
        let mut cur = Cursor::new(frame);
        let dec = rx.decode_frame(&mut cur).unwrap();
        assert_eq!(dec.cmd, orig.cmd);
        assert_eq!(dec.payload, orig.payload);
    }

    #[test]
    fn test_extended_32_frame_decode() {
        let raw = vec![0x07, 0x1A, 0x4C];
        let mut tx = NsoCipher::new();
        let mut rx = NsoCipher::new();
        tx.install_key_from_handshake(raw.clone());
        rx.install_key_from_handshake(raw);

        let payload = vec![0xABu8; 70_000];
        let mut wire = Vec::new();
        // Exact Class_fz.java extended frame: [-32, inner_cmd(-28), 4-byte BE length, payload]
        wire.push(tx.write_byte(CMD_EXTENDED_FRAME as u8));
        wire.push(tx.write_byte((-28i8) as u8));
        for b in (payload.len() as u32).to_be_bytes() {
            wire.push(tx.write_byte(b));
        }
        for &b in &payload {
            wire.push(tx.write_byte(b));
        }
        let mut cur = Cursor::new(wire);
        let dec = rx.decode_frame(&mut cur).unwrap();
        assert_eq!(dec.cmd, -28);
        assert_eq!(dec.payload.len(), 70_000);
    }

    #[test]
    fn test_blocking_reader_chunked_large_frame() {
        use std::net::TcpListener;
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let raw_key = vec![0x3A, 0x71, 0xC5, 0x09, 0x4E];
        let big_payload: Vec<u8> = (0..120_000).map(|i| (i % 251) as u8).collect();
        let expected = big_payload.clone();

        let srv = thread::spawn(move || {
            let (mut s, _) = listener.accept().unwrap();
            let mut sc = NsoCipher::new();
            let req = sc.decode_frame(&mut s).unwrap();
            assert_eq!(req.cmd, CMD_GET_KEY);
            // Send -27 key reply
            let mut key_pl = vec![raw_key.len() as u8];
            key_pl.extend_from_slice(&raw_key);
            let kframe = sc.encode_frame(&NsoMessage { cmd: CMD_GET_KEY, payload: key_pl });
            s.write_all(&kframe).unwrap();
            s.flush().unwrap();
            sc.install_key_from_handshake(raw_key);

            // Send a 120KB -32 extended packet in slow 20KB chunks (would corrupt old 25ms timeout reader!)
            let mut wire = Vec::with_capacity(big_payload.len() + 8);
            wire.push(sc.write_byte(CMD_EXTENDED_FRAME as u8));
            wire.push(sc.write_byte((-28i8) as u8));
            for b in (big_payload.len() as u32).to_be_bytes() {
                wire.push(sc.write_byte(b));
            }
            for &b in &big_payload {
                wire.push(sc.write_byte(b));
            }
            for chunk in wire.chunks(20_000) {
                s.write_all(chunk).unwrap();
                s.flush().unwrap();
                thread::sleep(Duration::from_millis(35));
            }
        });

        let mut client = NsoTcpClient::connect_and_handshake("127.0.0.1", port, None, 4000).unwrap();
        let deadline = Instant::now() + Duration::from_secs(3);
        let mut received = None;
        while Instant::now() < deadline {
            if let Some(m) = client.try_recv().unwrap() {
                received = Some(m);
                break;
            }
            thread::sleep(Duration::from_millis(10));
        }
        let msg = received.expect("Must receive full 120KB chunked extended frame without corruption");
        assert_eq!(msg.cmd, -28);
        assert_eq!(msg.payload, expected);
        client.shutdown();
        let _ = srv.join();
    }
}
