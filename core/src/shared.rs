//! Shared DTOs, persistent JSON stores (accounts, servers, proxies, global config),
//! and official NSO server list extracted from VTServerBootstrap.java.

use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProtocolVersion {
    V188,
    V217,
    V251,
}

impl ProtocolVersion {
    pub fn from_index(idx: u8) -> Self {
        match idx {
            0 => Self::V188,
            1 => Self::V217,
            _ => Self::V251,
        }
    }

    pub fn to_index(self) -> u8 {
        match self {
            Self::V188 => 0,
            Self::V217 => 1,
            Self::V251 => 2,
        }
    }

    pub fn from_str_code(s: &str) -> Self {
        match s.trim() {
            "188" | "1.8.8" => Self::V188,
            "217" | "2.1.7" => Self::V217,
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

    pub fn numeric_code(self) -> i32 {
        match self {
            Self::V188 => 188,
            Self::V217 => 217,
            Self::V251 => 251,
        }
    }

    pub fn short_code(self) -> &'static str {
        match self {
            Self::V188 => "188",
            Self::V217 => "217",
            Self::V251 => "251",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProxyKind {
    Direct = 0,
    Socks5 = 1,
    Http = 2,
}

impl ProxyKind {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => Self::Socks5,
            2 => Self::Http,
            _ => Self::Direct,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Direct => "DIRECT",
            Self::Socks5 => "SOCKS5",
            Self::Http => "HTTP",
        }
    }
}

#[derive(Debug, Clone)]
pub struct ServerEntry {
    pub id: u32,
    pub name: String,
    pub host: String,
    pub port: u16,
    pub server_type: u8,
    pub builtin: bool,
}

/// Official NSO servers directly from VTServerBootstrap.java in NSOVTIDOL source.
pub fn default_servers() -> Vec<ServerEntry> {
    vec![
        ServerEntry { id: 1,  name: "Tekkan (New)".into(), host: "27.0.12.108".into(),     port: 14445, server_type: 0, builtin: true },
        ServerEntry { id: 2,  name: "Fukiya".into(),       host: "nj5.teamobi.com".into(), port: 14444, server_type: 3, builtin: true },
        ServerEntry { id: 3,  name: "Sensha".into(),       host: "27.0.14.122".into(),     port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 4,  name: "Tone".into(),         host: "nj5.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 5,  name: "Bokken".into(),       host: "nj1.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 6,  name: "Shuriken".into(),     host: "nj2.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 7,  name: "Tessen".into(),       host: "nj2.teamobi.com".into(), port: 14444, server_type: 1, builtin: true },
        ServerEntry { id: 8,  name: "Kunai".into(),        host: "nj4.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 9,  name: "Katana".into(),       host: "nj3.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 10, name: "Sanzu".into(),        host: "nj5.teamobi.com".into(), port: 14444, server_type: 1, builtin: true },
        ServerEntry { id: 11, name: "Hirosaki".into(),     host: "nj6.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
        ServerEntry { id: 12, name: "Haruna (NEW)".into(), host: "nj8.teamobi.com".into(), port: 14444, server_type: 0, builtin: true },
    ]
}

#[derive(Debug, Clone)]
pub struct ProxyEntry {
    pub id: u32,
    pub name: String,
    pub kind: ProxyKind,
    pub host: String,
    pub port: u16,
    pub user: String,
    pub pass: String,
    pub last_ping_ms: i32,
    pub last_status: String,
}

#[derive(Debug, Clone)]
pub struct GameplayConfig {
    pub hp_min: u8,
    pub mp_min: u8,
    pub map_id: u16,
    pub zone_id: u8,
    pub attack_range: u16,
    pub skill_slot: u8,
    pub flags: u32,
}

// Bitmask flags matching NSOVTIDOL mainAuto switches
pub const FLAG_TANSAT: u32    = 1 << 0;
pub const FLAG_AUTO_POT: u32  = 1 << 1;
pub const FLAG_GOBACK: u32    = 1 << 2;
pub const FLAG_LOOT: u32      = 1 << 3;
pub const FLAG_SELL: u32      = 1 << 4;
pub const FLAG_PARTY: u32     = 1 << 5;
pub const FLAG_BUFF: u32      = 1 << 6;
pub const FLAG_ELITE: u32     = 1 << 7;
pub const FLAG_CAVE: u32      = 1 << 8;
pub const FLAG_PK_AM: u32     = 1 << 9;
pub const FLAG_CLONE: u32     = 1 << 10;
pub const FLAG_UPGRADE: u32   = 1 << 11;
pub const FLAG_RECONNECT: u32 = 1 << 12;
pub const FLAG_USE_FOOD: u32  = 1 << 13;
pub const FLAG_REVIVE_HERE: u32 = 1 << 14;

impl Default for GameplayConfig {
    fn default() -> Self {
        Self {
            hp_min: 70,
            mp_min: 45,
            map_id: 10,
            zone_id: 0,
            attack_range: 140,
            skill_slot: 0,
            flags: FLAG_TANSAT | FLAG_AUTO_POT | FLAG_GOBACK | FLAG_LOOT | FLAG_RECONNECT | FLAG_USE_FOOD,
        }
    }
}

impl GameplayConfig {
    pub fn has(&self, bit: u32) -> bool {
        (self.flags & bit) != 0
    }
}

#[derive(Debug, Clone)]
pub struct AccountRecord {
    pub id: u32,
    pub selected: bool,
    pub user: String,
    pub pass: String,
    pub char_name: String,
    pub server_id: u32,
    pub version: ProtocolVersion,
    pub proxy_id: u32, // 0 = direct
    pub group_name: String,
    pub auto_enabled: bool,
    pub config: GameplayConfig,
}

pub fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {}
            c => out.push(c),
        }
    }
    out
}

/// Simple TSV-like line-based persistence (zero external dependencies, crash-safe & human-readable).
/// Escapes tabs and newlines cleanly so passwords/usernames with special characters always round-trip.
fn esc_field(s: &str) -> String {
    s.replace('\\', "\\\\")
        .replace('\t', "\\t")
        .replace('\n', "\\n")
        .replace('\r', "")
}

fn unesc_field(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut chars = s.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some('t') => out.push('\t'),
                Some('n') => out.push('\n'),
                Some('\\') => out.push('\\'),
                Some(other) => {
                    out.push('\\');
                    out.push(other);
                }
                None => out.push('\\'),
            }
        } else {
            out.push(c);
        }
    }
    out
}

pub struct Persistence {
    pub root: PathBuf,
}

impl Persistence {
    pub fn new(root: &Path) -> Self {
        let _ = fs::create_dir_all(root);
        let _ = fs::create_dir_all(root.join("cache").join("img"));
        let _ = fs::create_dir_all(root.join("cache").join("mob"));
        let _ = fs::create_dir_all(root.join("cache").join("data"));
        Self { root: root.to_path_buf() }
    }

    pub fn save_accounts(&self, accounts: &[AccountRecord]) {
        let mut out = String::new();
        for a in accounts {
            out.push_str(&format!(
                "{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
                a.id,
                esc_field(&a.user),
                esc_field(&a.pass),
                esc_field(&a.char_name),
                a.server_id,
                a.version.to_index(),
                a.proxy_id,
                esc_field(&a.group_name),
                if a.auto_enabled { 1 } else { 0 },
                a.config.hp_min,
                a.config.mp_min,
                a.config.map_id,
                a.config.zone_id,
                a.config.attack_range,
                a.config.skill_slot,
                a.config.flags
            ));
        }
        let _ = fs::write(self.root.join("accounts.tsv"), out);
    }

    pub fn load_accounts(&self) -> Vec<AccountRecord> {
        let Ok(text) = fs::read_to_string(self.root.join("accounts.tsv")) else {
            return Vec::new();
        };
        let mut out = Vec::new();
        for line in text.lines() {
            let p: Vec<&str> = line.split('\t').collect();
            if p.len() < 16 {
                continue;
            }
            let Ok(id) = p[0].parse::<u32>() else { continue };
            out.push(AccountRecord {
                id,
                selected: false,
                user: unesc_field(p[1]),
                pass: unesc_field(p[2]),
                char_name: unesc_field(p[3]),
                server_id: p[4].parse().unwrap_or(1),
                version: ProtocolVersion::from_index(p[5].parse().unwrap_or(2)),
                proxy_id: p[6].parse().unwrap_or(0),
                group_name: unesc_field(p[7]),
                auto_enabled: p[8] == "1",
                config: GameplayConfig {
                    hp_min: p[9].parse().unwrap_or(70),
                    mp_min: p[10].parse().unwrap_or(45),
                    map_id: p[11].parse().unwrap_or(10),
                    zone_id: p[12].parse().unwrap_or(0),
                    attack_range: p[13].parse().unwrap_or(140),
                    skill_slot: p[14].parse().unwrap_or(0),
                    flags: p[15].parse().unwrap_or(GameplayConfig::default().flags),
                },
            });
        }
        out
    }

    pub fn save_servers(&self, servers: &[ServerEntry]) {
        let mut out = String::new();
        for s in servers {
            out.push_str(&format!(
                "{}\t{}\t{}\t{}\t{}\t{}\n",
                s.id,
                esc_field(&s.name),
                esc_field(&s.host),
                s.port,
                s.server_type,
                if s.builtin { 1 } else { 0 }
            ));
        }
        let _ = fs::write(self.root.join("servers.tsv"), out);
    }

    pub fn load_servers(&self) -> Vec<ServerEntry> {
        let Ok(text) = fs::read_to_string(self.root.join("servers.tsv")) else {
            return default_servers();
        };
        let mut out = Vec::new();
        for line in text.lines() {
            let p: Vec<&str> = line.split('\t').collect();
            if p.len() < 6 { continue; }
            let Ok(id) = p[0].parse::<u32>() else { continue };
            out.push(ServerEntry {
                id,
                name: unesc_field(p[1]),
                host: unesc_field(p[2]),
                port: p[3].parse().unwrap_or(14444),
                server_type: p[4].parse().unwrap_or(0),
                builtin: p[5] == "1",
            });
        }
        if out.is_empty() { default_servers() } else { out }
    }

    pub fn save_proxies(&self, proxies: &[ProxyEntry]) {
        let mut out = String::new();
        for pr in proxies {
            out.push_str(&format!(
                "{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
                pr.id,
                esc_field(&pr.name),
                pr.kind as u8,
                esc_field(&pr.host),
                pr.port,
                esc_field(&pr.user),
                esc_field(&pr.pass)
            ));
        }
        let _ = fs::write(self.root.join("proxies.tsv"), out);
    }

    pub fn load_proxies(&self) -> Vec<ProxyEntry> {
        let Ok(text) = fs::read_to_string(self.root.join("proxies.tsv")) else {
            return Vec::new();
        };
        let mut out = Vec::new();
        for line in text.lines() {
            let p: Vec<&str> = line.split('\t').collect();
            if p.len() < 7 { continue; }
            let Ok(id) = p[0].parse::<u32>() else { continue };
            out.push(ProxyEntry {
                id,
                name: unesc_field(p[1]),
                kind: ProxyKind::from_u8(p[2].parse().unwrap_or(1)),
                host: unesc_field(p[3]),
                port: p[4].parse().unwrap_or(1080),
                user: unesc_field(p[5]),
                pass: unesc_field(p[6]),
                last_ping_ms: -1,
                last_status: "Chưa test".into(),
            });
        }
        out
    }

    pub fn save_global_config(&self, cfg: &GameplayConfig) {
        let out = format!(
            "{}\t{}\t{}\t{}\t{}\t{}\t{}\n",
            cfg.hp_min, cfg.mp_min, cfg.map_id, cfg.zone_id, cfg.attack_range, cfg.skill_slot, cfg.flags
        );
        let _ = fs::write(self.root.join("global_config.tsv"), out);
    }

    pub fn load_global_config(&self) -> GameplayConfig {
        let Ok(text) = fs::read_to_string(self.root.join("global_config.tsv")) else {
            return GameplayConfig::default();
        };
        let p: Vec<&str> = text.trim().split('\t').collect();
        if p.len() < 7 {
            return GameplayConfig::default();
        }
        GameplayConfig {
            hp_min: p[0].parse().unwrap_or(70),
            mp_min: p[1].parse().unwrap_or(45),
            map_id: p[2].parse().unwrap_or(10),
            zone_id: p[3].parse().unwrap_or(0),
            attack_range: p[4].parse().unwrap_or(140),
            skill_slot: p[5].parse().unwrap_or(0),
            flags: p[6].parse().unwrap_or(GameplayConfig::default().flags),
        }
    }

    pub fn save_cached_image(&self, img_id: i32, bytes: &[u8]) {
        if bytes.len() >= 8 {
            let _ = fs::write(self.root.join("cache").join("img").join(format!("{}.png", img_id)), bytes);
        }
    }

    pub fn save_cached_data(&self, name: &str, bytes: &[u8]) {
        if !bytes.is_empty() {
            let _ = fs::write(self.root.join("cache").join("data").join(name), bytes);
        }
    }
}
