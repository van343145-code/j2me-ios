//! Authentic NSO (TeaMobi / NSOVTIDOL) TCP binary protocol & rolling XOR cipher.
//! Ported from Class_dl.java, Class_fz.java, Class_hj.java, Class_at.java,
//! VTServerBootstrap.java, and ZClientVersion.java.

use std::io::{self, Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::time::Duration;

/// Command constants verified against Class_hj.java, Class_fz.java & Class_at.java.
pub const CMD_GET_KEY: i8 = -27;
pub const CMD_NOT_MAP: i8 = -28;
pub const CMD_NOT_LOGIN: i8 = -29;
pub const CMD_SUB: i8 = -30;
pub const CMD_EXTENDED: i8 = -32;

pub const CMD_ALERT_DIALOG: i8 = -26;
pub const CMD_CHAT_MAP: i8 = -23;
pub const CMD_MAP_INFO: i8 = -18;
pub const CMD_MOVE: i8 = 1;
pub const CMD_CHANGE_ZONE: i8 = 21;

pub const SUB_CLIENT_INFO: i8 = -125;
pub const SUB_SELECT_CHAR: i8 = -126;
pub const SUB_LOGIN: i8 = -127;

pub const CLIENT_MD5_TOKEN: &str = "5093e3a0275dc3dfa641f2eaa760a2d6";
pub const MAX_FRAME_LEN: usize = 16 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProtocolVersion {
    V188 = 0,
    V217 = 1,
    V251 = 2,
}

impl ProtocolVersion {
    pub fn from_index(index: u8) -> Self {
        match index {
            0 => Self::V188,
            1 => Self::V217,
            _ => Self::V251,
        }
    }

    pub fn from_str_code(s: &str) -> Self {
        match s.trim() {
            "188" | "1.8.8" | "0" => Self::V188,
            "217" | "2.1.7" | "1" => Self::V217,
            _ => Self::V251,
        }
    }

    pub fn version_string(self) -> &'static str {
        match self {
            Self::V188 => "1.8.8",
            Self::V217 => "2.1.7",
            Self::V251 => "2.5.1",
        }
    }

    pub fn short_code(self) -> &'static str {
        match self {
            Self::V188 => "188",
            Self::V217 => "217",
            Self::V251 => "251",
        }
    }

    pub fn numeric_code(self) -> i32 {
        match self {
            Self::V188 => 188,
            Self::V217 => 217,
            Self::V251 => 251,
        }
    }
}

/// Rolling XOR stream cipher matching Class_dl.java & Class_fz.java.
#[derive(Debug, Clone, Default)]
pub struct NsoCipher {
    key: Option<Vec<u8>>,
    cur_r: usize,
    cur_w: usize,
}

impl NsoCipher {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn is_ready(&self) -> bool {
        self.key.is_some()
    }

    /// Parse the payload of server command -27 (Class_fz.java lines 62-68).
    /// Key derivation: `for i in 1..size { key[i] ^= key[i-1]; }`.
    pub fn install_handshake_payload(&mut self, payload: &[u8]) -> io::Result<()> {
        if payload.is_empty() {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "EMPTY_HANDSHAKE_KEY"));
        }
        let size = payload[0] as usize;
        if size == 0 || size > 127 || 1 + size > payload.len() {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "INVALID_HANDSHAKE_KEY_LEN"));
        }
        let mut derived = payload[1..1 + size].to_vec();
        for i in 1..size {
            derived[i] ^= derived[i - 1];
        }
        self.key = Some(derived);
        self.cur_r = 0;
        self.cur_w = 0;
        Ok(())
    }

    #[inline]
    pub fn encode_byte(&mut self, b: u8) -> u8 {
        if let Some(ref k) = self.key {
            let out = b ^ k[self.cur_w];
            self.cur_w = (self.cur_w + 1) % k.len();
            out
        } else {
            b
        }
    }

    #[inline]
    pub fn decode_byte(&mut self, b: u8) -> u8 {
        if let Some(ref k) = self.key {
            let out = b ^ k[self.cur_r];
            self.cur_r = (self.cur_r + 1) % k.len();
            out
        } else {
            b
        }
    }

    /// Encode a single NSO packet frame matching Class_dl.b(Class_el).
    pub fn encode_frame(&mut self, cmd: i8, payload: &[u8]) -> Vec<u8> {
        let len = payload.len();
        let mut out = Vec::with_capacity(3 + len);
        let cmd_u8 = cmd as u8;
        if self.is_ready() {
            out.push(self.encode_byte(cmd_u8));
            if cmd != CMD_GET_KEY {
                out.push(self.encode_byte(((len >> 8) & 0xFF) as u8));
                out.push(self.encode_byte((len & 0xFF) as u8));
            } else {
                out.push(((len >> 8) & 0xFF) as u8);
                out.push((len & 0xFF) as u8);
            }
            for &b in payload {
                out.push(self.encode_byte(b));
            }
        } else {
            out.push(cmd_u8);
            out.push(((len >> 8) & 0xFF) as u8);
            out.push((len & 0xFF) as u8);
            out.extend_from_slice(payload);
        }
        out
    }

    /// Read and decode one complete NSO packet frame matching Class_fz.run().
    pub fn read_frame<R: Read>(&mut self, reader: &mut R) -> io::Result<NsoMessage> {
        let mut one = [0u8; 1];
        reader.read_exact(&mut one)?;
        let mut cmd = self.decode_byte(one[0]) as i8;

        let length: usize = if cmd == CMD_EXTENDED {
            reader.read_exact(&mut one)?;
            cmd = self.decode_byte(one[0]) as i8;
            let mut hdr = [0u8; 4];
            reader.read_exact(&mut hdr)?;
            let mut n = 0usize;
            for b in hdr {
                n = (n << 8) | (self.decode_byte(b) as usize);
            }
            n
        } else if self.is_ready() {
            let mut hdr = [0u8; 2];
            reader.read_exact(&mut hdr)?;
            let hi = self.decode_byte(hdr[0]) as usize;
            let lo = self.decode_byte(hdr[1]) as usize;
            (hi << 8) | lo
        } else {
            let mut hdr = [0u8; 2];
            reader.read_exact(&mut hdr)?;
            ((hdr[0] as usize) << 8) | (hdr[1] as usize)
        };

        if length > MAX_FRAME_LEN {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "INVALID_FRAME_LENGTH"));
        }

        let mut payload = vec![0u8; length];
        reader.read_exact(&mut payload)?;
        if self.is_ready() {
            for b in &mut payload {
                *b = self.decode_byte(*b);
            }
        }
        Ok(NsoMessage { cmd, payload })
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NsoMessage {
    pub cmd: i8,
    pub payload: Vec<u8>,
}

#[derive(Debug, Default)]
pub struct NsoWriter {
    buf: Vec<u8>,
}

impl NsoWriter {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn write_i8(&mut self, v: i8) { self.buf.push(v as u8); }
    pub fn write_u8(&mut self, v: u8) { self.buf.push(v); }
    pub fn write_bool(&mut self, v: bool) { self.buf.push(if v { 1 } else { 0 }); }
    pub fn write_i16(&mut self, v: i16) { self.buf.extend_from_slice(&v.to_be_bytes()); }
    pub fn write_i32(&mut self, v: i32) { self.buf.extend_from_slice(&v.to_be_bytes()); }
    pub fn write_utf(&mut self, s: &str) {
        let bytes = s.as_bytes();
        let len = bytes.len().min(u16::MAX as usize) as u16;
        self.buf.extend_from_slice(&len.to_be_bytes());
        self.buf.extend_from_slice(&bytes[..len as usize]);
    }
    pub fn into_bytes(self) -> Vec<u8> { self.buf }
}

pub struct NsoReader<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> NsoReader<'a> {
    pub fn new(data: &'a [u8]) -> Self { Self { data, pos: 0 } }
    pub fn remaining(&self) -> usize { self.data.len().saturating_sub(self.pos) }
    pub fn read_u8(&mut self) -> Option<u8> {
        let b = *self.data.get(self.pos)?;
        self.pos += 1;
        Some(b)
    }
    pub fn read_i8(&mut self) -> Option<i8> { self.read_u8().map(|b| b as i8) }
    pub fn read_bool(&mut self) -> Option<bool> { self.read_u8().map(|b| b != 0) }
    pub fn read_i16(&mut self) -> Option<i16> {
        if self.remaining() < 2 { return None; }
        let v = i16::from_be_bytes([self.data[self.pos], self.data[self.pos + 1]]);
        self.pos += 2;
        Some(v)
    }
    pub fn read_i32(&mut self) -> Option<i32> {
        if self.remaining() < 4 { return None; }
        let v = i32::from_be_bytes([
            self.data[self.pos], self.data[self.pos + 1],
            self.data[self.pos + 2], self.data[self.pos + 3],
        ]);
        self.pos += 4;
        Some(v)
    }
    pub fn read_utf(&mut self) -> Option<String> {
        let len = self.read_i16()? as u16 as usize;
        if self.remaining() < len { return None; }
        let s = String::from_utf8_lossy(&self.data[self.pos..self.pos + len]).into_owned();
        self.pos += len;
        Some(s)
    }
}

/// Parsed real MAP_INFO (-18) payload matching Class_at.u(Class_el) lines 30091-30243.
#[derive(Debug, Clone)]
pub struct ParsedMapInfo {
    pub player_x: i32,
    pub player_y: i32,
    pub waypoints: Vec<(i16, i16, i16, i16)>,
    pub mobs: Vec<ParsedMob>,
    pub npcs: Vec<ParsedNpc>,
    pub map_name: Option<String>,
}

#[derive(Debug, Clone)]
pub struct ParsedMob {
    pub id: i32,
    pub template_id: i16,
    pub hp: i32,
    pub max_hp: i32,
    pub level: u8,
    pub x: i32,
    pub y: i32,
    pub is_boss: bool,
}

#[derive(Debug, Clone)]
pub struct ParsedNpc {
    pub template_id: u8,
    pub x: i32,
    pub y: i32,
}

pub fn parse_map_info(payload: &[u8], is_new_protocol: bool) -> Option<ParsedMapInfo> {
    let mut r = NsoReader::new(payload);
    let player_x = r.read_i16()? as i32;
    let player_y = r.read_i16()? as i32;

    let n_wp = r.read_i8()?.max(0) as usize;
    let mut waypoints = Vec::with_capacity(n_wp);
    for _ in 0..n_wp {
        waypoints.push((r.read_i16()?, r.read_i16()?, r.read_i16()?, r.read_i16()?));
    }

    let n_mobs = r.read_i8()?.max(0) as usize;
    let mut mobs = Vec::with_capacity(n_mobs);
    for i in 0..n_mobs {
        let _b1 = r.read_bool()?;
        let _b2 = r.read_bool()?;
        let _b3 = r.read_bool()?;
        let _b4 = r.read_bool()?;
        let _b5 = r.read_bool()?;
        let template_id = if is_new_protocol { r.read_i16()? } else { r.read_u8()? as i16 };
        let _sys = r.read_i8()?;
        let hp = r.read_i32()?;
        let level = r.read_u8()?;
        let max_hp = r.read_i32()?.max(1);
        let x = r.read_i16()? as i32;
        let y = r.read_i16()? as i32;
        let _status = r.read_i8()?;
        let _lvl_boss = r.read_i8()?;
        let is_boss = r.read_bool()?;
        mobs.push(ParsedMob { id: i as i32, template_id, hp, max_hp, level, x, y, is_boss });
    }

    // BuNhin list
    let n_bn = r.read_i8().unwrap_or(0).max(0) as usize;
    for _ in 0..n_bn {
        let _ = r.read_utf()?;
        let _ = r.read_i16()?;
        let _ = r.read_i16()?;
    }

    // NPC list
    let n_npcs = r.read_i8().unwrap_or(0).max(0) as usize;
    let mut npcs = Vec::with_capacity(n_npcs);
    for _ in 0..n_npcs {
        let _status = r.read_i8()?;
        let x = r.read_i16()? as i32;
        let y = r.read_i16()? as i32;
        let template_id = r.read_u8()?;
        npcs.push(ParsedNpc { template_id, x, y });
    }

    // ItemMap list
    let n_items = r.read_i8().unwrap_or(0).max(0) as usize;
    for _ in 0..n_items {
        let _ = r.read_i16()?;
        let _ = r.read_i16()?;
        let _ = r.read_i16()?;
        let _ = r.read_i16()?;
    }

    let map_name = r.read_utf();
    Some(ParsedMapInfo { player_x, player_y, waypoints, mobs, npcs, map_name })
}

/// Parsed character slot from CMD_NOT_MAP (-28) sub-command -126 (Class_at.java lines 26075-26224).
#[derive(Debug, Clone)]
pub struct ParsedCharSlot {
    pub gender: i8,
    pub name: String,
    pub sect: String,
    pub level: u8,
    pub head: i16,
    pub weapon: i16,
    pub body: i16,
    pub leg: i16,
}

pub fn parse_char_list(payload: &[u8]) -> Option<Vec<ParsedCharSlot>> {
    let mut r = NsoReader::new(payload);
    let sub = r.read_i8()?;
    if sub != SUB_SELECT_CHAR {
        return None;
    }
    let count = r.read_i8()?.max(0) as usize;
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        let gender = r.read_i8()?;
        let name = r.read_utf()?;
        let sect = r.read_utf()?;
        let level = r.read_u8()?;
        let head = r.read_i16()?;
        let weapon = r.read_i16()?;
        let body = r.read_i16()?;
        let leg = r.read_i16()?;
        out.push(ParsedCharSlot { gender, name, sect, level, head, weapon, body, leg });
    }
    Some(out)
}

pub fn build_key_request() -> NsoMessage {
    NsoMessage { cmd: CMD_GET_KEY, payload: Vec::new() }
}

pub fn build_client_info(version: ProtocolVersion) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_CLIENT_INFO);
    w.write_u8(0);
    w.write_u8(1);
    w.write_bool(false);
    w.write_i32(420);
    w.write_i32(252);
    w.write_bool(false);
    w.write_bool(true);
    w.write_utf("NSOVTIDOL-iOS-ARM64");
    if version.numeric_code() >= 217 {
        w.write_utf(CLIENT_MD5_TOKEN);
    }
    w.write_u8(0);
    w.write_i32(0);
    w.write_u8(0);
    w.write_i32(0);
    w.write_utf("NSOVTIDOL");
    if version.numeric_code() >= 251 {
        w.write_bool(true);
    }
    NsoMessage { cmd: CMD_NOT_LOGIN, payload: w.into_bytes() }
}

pub fn build_login(
    user: &str,
    pass: &str,
    version: ProtocolVersion,
    random_token: &str,
    server_type: u8,
) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_LOGIN);
    w.write_utf(user);
    w.write_utf(pass);
    w.write_utf(version.version_string());
    w.write_utf("");
    w.write_utf("");
    w.write_utf(random_token);
    w.write_u8(server_type);
    NsoMessage { cmd: CMD_NOT_LOGIN, payload: w.into_bytes() }
}

pub fn build_select_char(char_name: &str) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_SELECT_CHAR);
    w.write_utf(char_name);
    NsoMessage { cmd: CMD_NOT_MAP, payload: w.into_bytes() }
}

pub fn build_move(x: i16, y: i16) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i16(x);
    w.write_i16(y);
    NsoMessage { cmd: CMD_MOVE, payload: w.into_bytes() }
}

pub fn build_change_zone(zone_id: u8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_u8(zone_id);
    NsoMessage { cmd: CMD_CHANGE_ZONE, payload: w.into_bytes() }
}

pub fn build_chat(text: &str) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_utf(text);
    NsoMessage { cmd: CMD_CHAT_MAP, payload: w.into_bytes() }
}

pub struct NsoTcpClient {
    stream: TcpStream,
    pub cipher: NsoCipher,
}

impl NsoTcpClient {
    pub fn connect_and_handshake(host: &str, port: u16, timeout_ms: u64) -> io::Result<Self> {
        let addr_str = format!("{}:{}", host, port);
        let addr = addr_str
            .to_socket_addrs()?
            .next()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "DNS_RESOLVE_FAILED"))?;
        let stream = TcpStream::connect_timeout(&addr, Duration::from_millis(timeout_ms))?;
        stream.set_nodelay(true)?;
        stream.set_read_timeout(Some(Duration::from_millis(timeout_ms)))?;
        stream.set_write_timeout(Some(Duration::from_millis(timeout_ms)))?;

        let mut client = Self { stream, cipher: NsoCipher::new() };
        client.send(&build_key_request())?;
        let msg = client.recv()?;
        if msg.cmd != CMD_GET_KEY {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                format!("EXPECTED_KEY_HANDSHAKE_GOT_{}", msg.cmd),
            ));
        }
        client.cipher.install_handshake_payload(&msg.payload)?;
        client.stream.set_read_timeout(Some(Duration::from_millis(120)))?;
        Ok(client)
    }

    pub fn send(&mut self, msg: &NsoMessage) -> io::Result<()> {
        let raw = self.cipher.encode_frame(msg.cmd, &msg.payload);
        self.stream.write_all(&raw)?;
        self.stream.flush()
    }

    pub fn recv(&mut self) -> io::Result<NsoMessage> {
        self.cipher.read_frame(&mut self.stream)
    }

    pub fn try_recv(&mut self) -> io::Result<Option<NsoMessage>> {
        match self.cipher.read_frame(&mut self.stream) {
            Ok(m) => Ok(Some(m)),
            Err(e) if e.kind() == io::ErrorKind::WouldBlock || e.kind() == io::ErrorKind::TimedOut => Ok(None),
            Err(e) => Err(e),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn test_xor_key_derivation_and_roundtrip() {
        let raw_key_payload = vec![4u8, 0x12, 0x34, 0x56, 0x78];
        let mut client_cipher = NsoCipher::new();
        let mut server_cipher = NsoCipher::new();
        client_cipher.install_handshake_payload(&raw_key_payload).unwrap();
        server_cipher.install_handshake_payload(&raw_key_payload).unwrap();

        let login_msg = build_login("tester01", "secret", ProtocolVersion::V251, "rnd123", 0);
        let wire = client_cipher.encode_frame(login_msg.cmd, &login_msg.payload);
        assert_ne!(wire[0], login_msg.cmd as u8);

        let decoded = server_cipher.read_frame(&mut Cursor::new(wire)).unwrap();
        assert_eq!(decoded, login_msg);
    }

    #[test]
    fn test_extended_32_frame_decode() {
        let mut enc = NsoCipher::new();
        let mut dec = NsoCipher::new();
        let key = vec![3u8, 0xAA, 0x55, 0x19];
        enc.install_handshake_payload(&key).unwrap();
        dec.install_handshake_payload(&key).unwrap();

        let body = vec![0x42u8; 300];
        let mut wire = Vec::new();
        wire.push(enc.encode_byte(CMD_EXTENDED as u8));
        wire.push(enc.encode_byte(CMD_SUB as u8));
        for b in (body.len() as u32).to_be_bytes() {
            wire.push(enc.encode_byte(b));
        }
        for &b in &body {
            wire.push(enc.encode_byte(b));
        }
        let msg = dec.read_frame(&mut Cursor::new(wire)).unwrap();
        assert_eq!(msg.cmd, CMD_SUB);
        assert_eq!(msg.payload, body);
    }
}
