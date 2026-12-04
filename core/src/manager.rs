//! Multi-instance NSO Account Manager (zero global statics per account).
//! Supports 10+ accounts with checkbox selection, synchronized AutoConfig,
//! real terrain physics stepping while headless, optional live NSO TCP login,
//! and on-demand single-account UI window attachment.

use std::collections::VecDeque;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::protocol::{
    build_change_zone, build_client_info, build_login, build_move, build_select_char,
    NsoTcpClient, ProtocolVersion,
};
use crate::terrain::{MapRegistry, PhysicsBody};

#[derive(Debug, Clone)]
pub struct AutoConfig {
    pub enabled: bool,
    pub hp_min: u8,
    pub mp_min: u8,
    pub map_id: u16,
    pub zone_id: u8,
    pub auto_attack: bool,
    pub auto_pot: bool,
    pub auto_goback: bool,
    pub auto_loot: bool,
    pub auto_sell: bool,
    pub auto_party: bool,
    pub auto_buff: bool,
    pub auto_elite: bool,
    pub auto_cave: bool,
    pub auto_pk: bool,
    pub auto_clone: bool,
    pub auto_upgrade: bool,
    pub auto_reconnect: bool,
}

impl Default for AutoConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            hp_min: 70,
            mp_min: 50,
            map_id: 10,
            zone_id: 5,
            auto_attack: true,
            auto_pot: true,
            auto_goback: true,
            auto_loot: true,
            auto_sell: false,
            auto_party: false,
            auto_buff: false,
            auto_elite: false,
            auto_cave: false,
            auto_pk: false,
            auto_clone: false,
            auto_upgrade: false,
            auto_reconnect: true,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionState {
    Offline,
    Connecting,
    HeadlessSim,
    OnlineTcp,
}

impl SessionState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Offline => "OFFLINE",
            Self::Connecting => "CONNECTING",
            Self::HeadlessSim => "ONLINE_SIM",
            Self::OnlineTcp => "ONLINE_TCP",
        }
    }
}

#[derive(Debug, Clone)]
pub struct AccountSession {
    pub id: u32,
    pub selected: bool,
    pub user: String,
    pub pass: String,
    pub char_name: String,
    pub server_host: String,
    pub server_port: u16,
    pub version: ProtocolVersion,
    pub state: SessionState,
    pub level: u16,
    pub hp: u8,
    pub mp: u8,
    pub yen: u64,
    pub kills: u32,
    pub head_style: u8,
    pub body_style: u8,
    pub leg_style: u8,
    pub sel_skill: u8,
    pub body: PhysicsBody,
    pub auto: AutoConfig,
    pub last_note: String,
    pub packets_rx: u64,
}

pub struct AccountManager {
    pub accounts: Vec<AccountSession>,
    pub viewed_account_id: Option<u32>,
    pub maps: MapRegistry,
    pub logs: VecDeque<String>,
    pub tick_counter: u64,
    pub next_id: u32,
    pub boss_hp: u8,
    pub dark_map: bool,
}

impl AccountManager {
    pub fn new(maps_dir: &Path) -> Self {
        let maps = MapRegistry::load_from_dir(maps_dir);
        let mut mgr = Self {
            accounts: Vec::new(),
            viewed_account_id: Some(1),
            maps,
            logs: VecDeque::with_capacity(80),
            tick_counter: 0,
            next_id: 1,
            boss_hp: 92,
            dark_map: false,
        };
        mgr.seed_default_10_accounts();
        mgr.push_log("[CORE] Khởi tạo NSOVTIDOL Multi-Instance Core (Rust ARM64/x64) + 10 TK đồng bộ");
        mgr
    }

    fn seed_default_10_accounts(&mut self) {
        let map = self.maps.get_or_default(10);
        for i in 0..10u32 {
            let id = self.next_id;
            self.next_id += 1;
            let px = 340 + ((i as i32) % 6) * 28;
            let py = map.find_street_spawn_y(px);
            let mut auto = AutoConfig::default();
            auto.map_id = 10;
            auto.zone_id = 5;
            self.accounts.push(AccountSession {
                id,
                selected: true,
                user: format!("nso_acc_{:02}", id),
                pass: String::new(),
                char_name: format!("NinjaPro{:02}", id),
                server_host: String::new(),
                server_port: 14444,
                version: ProtocolVersion::V251,
                state: SessionState::HeadlessSim,
                level: 70 + (id as u16) * 2,
                hp: 86 + (id % 13) as u8,
                mp: 78 + (id % 17) as u8,
                yen: 3500 + (id as u64) * 420,
                kills: 0,
                head_style: (i % 4) as u8,
                body_style: (i % 2) as u8,
                leg_style: (i % 3) as u8,
                sel_skill: (i % 5) as u8,
                body: PhysicsBody {
                    x: px,
                    y: py,
                    vx: 0,
                    vy: 0,
                    dir: if i % 2 == 0 { 1 } else { -1 },
                    on_ground: true,
                },
                auto,
                last_note: "Đang chạy Auto ẩn đúng địa hình".to_string(),
                packets_rx: 0,
            });
        }
    }

    pub fn push_log(&mut self, msg: impl Into<String>) {
        let secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs() % 86400)
            .unwrap_or(0);
        let h = (secs / 3600 + 7) % 24;
        let m = (secs / 60) % 60;
        let s = secs % 60;
        if self.logs.len() >= 80 {
            self.logs.pop_front();
        }
        self.logs.push_back(format!("[{:02}:{:02}:{:02}] {}", h, m, s, msg.into()));
    }

    pub fn select_all(&mut self, checked: bool) {
        for a in &mut self.accounts {
            a.selected = checked;
        }
    }

    pub fn select_range(&mut self, from: u32, to: u32) {
        for a in &mut self.accounts {
            a.selected = a.id >= from && a.id <= to;
        }
    }

    pub fn toggle_select(&mut self, id: u32, checked: bool) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.selected = checked;
        }
    }

    pub fn toggle_auto_single(&mut self, id: u32) {
        let mut log_line = None;
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.auto.enabled = !a.auto.enabled;
            if a.auto.enabled && a.state == SessionState::Offline {
                a.state = SessionState::HeadlessSim;
            }
            a.last_note = if a.auto.enabled {
                "Auto: BẬT".to_string()
            } else {
                "Auto: TẮT (Đứng yên)".to_string()
            };
            log_line = Some(format!(
                "[#{} {}] Auto lẻ -> {}",
                a.id,
                a.user,
                if a.auto.enabled { "BẬT" } else { "TẮT" }
            ));
        }
        if let Some(l) = log_line {
            self.push_log(l);
        }
    }

    /// Apply identical AutoConfig to ALL checked accounts (`selected == true`) and toggle them in sync!
    pub fn sync_auto_selected(&mut self, cfg: AutoConfig, turn_on: bool) -> usize {
        let map = self.maps.get_or_default(cfg.map_id);
        let mut count = 0usize;
        for (idx, a) in self.accounts.iter_mut().enumerate() {
            if !a.selected {
                continue;
            }
            count += 1;
            if turn_on {
                let map_changed = a.auto.map_id != cfg.map_id;
                a.auto = cfg.clone();
                a.auto.enabled = true;
                if a.state == SessionState::Offline {
                    a.state = SessionState::HeadlessSim;
                }
                if map_changed {
                    let spawn_x = (map.default_spawn_x() + ((idx as i32) % 5) * 18)
                        .clamp(72, map.px_width() - 72);
                    let spawn_y = map.find_street_spawn_y(spawn_x);
                    a.body.x = spawn_x;
                    a.body.y = spawn_y;
                    a.body.vy = 0;
                    a.body.on_ground = true;
                }
                a.last_note = format!(
                    "Đồng bộ {} K{} (HP<{}% MP<{}%)",
                    map.name, cfg.zone_id, cfg.hp_min, cfg.mp_min
                );
            } else {
                a.auto.enabled = false;
                a.last_note = "Auto: TẮT (Đứng yên giữ socket)".to_string();
            }
        }
        if turn_on {
            self.push_log(format!(
                "[ĐỒNG BỘ {} TK] BẬT AUTO -> {} K{} · HP<{}% MP<{}% · {}{}{}{}",
                count,
                map.name,
                cfg.zone_id,
                cfg.hp_min,
                cfg.mp_min,
                if cfg.auto_attack { "Tàn sát " } else { "" },
                if cfg.auto_loot { "Nhặt " } else { "" },
                if cfg.auto_party || cfg.auto_buff { "PT/Buff " } else { "" },
                if cfg.auto_elite { "TA/TL" } else { "" }
            ));
        } else {
            self.push_log(format!(
                "[ĐỒNG BỘ {} TK] Đã TẮT Auto đồng loạt (giữ Online)",
                count
            ));
        }
        count
    }

    pub fn set_viewed_account(&mut self, id: Option<u32>) {
        if let Some(target_id) = id {
            if let Some(a) = self.accounts.iter_mut().find(|x| x.id == target_id) {
                if a.state == SessionState::Offline {
                    a.state = SessionState::HeadlessSim;
                }
                self.viewed_account_id = Some(target_id);
                let msg = format!(
                    "[UI] Mở cửa sổ game -> #{} {} (Map {})",
                    a.id, a.user, a.auto.map_id
                );
                self.push_log(msg);
            }
        } else {
            if self.viewed_account_id.is_some() {
                self.viewed_account_id = None;
                self.push_log("[UI] Đóng cửa sổ game — toàn bộ TK tiếp tục chạy ẩn (GPU 0 FPS)");
            }
        }
    }

    pub fn control_viewed(&mut self, action: &str, arg: i32) {
        let Some(vid) = self.viewed_account_id else {
            return;
        };
        let Some(idx) = self.accounts.iter().position(|a| a.id == vid) else {
            return;
        };
        let map = self.maps.get_or_default(self.accounts[idx].auto.map_id);
        let a = &mut self.accounts[idx];
        match action {
            "left" => {
                for _ in 0..4 {
                    a.body.step(&map, -1, false);
                }
            }
            "right" => {
                for _ in 0..4 {
                    a.body.step(&map, 1, false);
                }
            }
            "jump" => {
                a.body.step(&map, a.body.dir, true);
            }
            "skill" => {
                a.sel_skill = (arg.clamp(0, 4)) as u8;
                a.yen += 160;
                a.kills += 1;
                self.boss_hp = if self.boss_hp <= 16 { 100 } else { self.boss_hp - 16 };
            }
            "zone" => {
                a.auto.zone_id = (a.auto.zone_id + 1) % 20;
            }
            "hp_pot" => {
                a.hp = 100;
            }
            "mp_pot" => {
                a.mp = 100;
            }
            _ => {}
        }
    }

    /// Bulk import lines formatted as `user|pass|host:port|ver|char`
    pub fn bulk_import(&mut self, text: &str) -> usize {
        let mut added = 0usize;
        let default_map = self.maps.get_or_default(10);
        for raw in text.lines() {
            let line = raw.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let parts: Vec<&str> = line.split('|').map(|s| s.trim()).collect();
            let user = parts.first().copied().unwrap_or("");
            if user.is_empty() {
                continue;
            }
            let pass = parts.get(1).copied().unwrap_or("").to_string();
            let (host, port) = if let Some(ep) = parts.get(2) {
                if let Some((h, p)) = ep.split_once(':') {
                    (h.to_string(), p.parse::<u16>().unwrap_or(14444))
                } else {
                    (ep.to_string(), 14444)
                }
            } else {
                (String::new(), 14444)
            };
            let ver = ProtocolVersion::from_str_code(parts.get(3).copied().unwrap_or("251"));
            let char_name = parts
                .get(4)
                .filter(|s| !s.is_empty())
                .map(|s| s.to_string())
                .unwrap_or_else(|| user.chars().take(12).collect());

            let id = self.next_id;
            self.next_id += 1;
            let px = 380 + ((id as i32) % 5) * 24;
            let py = default_map.find_street_spawn_y(px);
            self.accounts.push(AccountSession {
                id,
                selected: true,
                user: user.to_string(),
                pass,
                char_name,
                server_host: host,
                server_port: port,
                version: ver,
                state: SessionState::HeadlessSim,
                level: 75,
                hp: 100,
                mp: 100,
                yen: 0,
                kills: 0,
                head_style: (id % 4) as u8,
                body_style: (id % 2) as u8,
                leg_style: (id % 3) as u8,
                sel_skill: 0,
                body: PhysicsBody {
                    x: px,
                    y: py,
                    vx: 0,
                    vy: 0,
                    dir: 1,
                    on_ground: true,
                },
                auto: AutoConfig::default(),
                last_note: "Mới nhập hàng loạt".to_string(),
                packets_rx: 0,
            });
            added += 1;
        }
        if added > 0 {
            self.push_log(format!("[QLTK] Đã nhập thêm +{} tài khoản mới", added));
        }
        added
    }

    /// Real physics + headless auto tick (runs continuously even when UI window is closed!).
    pub fn step_tick(&mut self) {
        self.tick_counter += 1;
        let maps = &self.maps;
        let mut boss_hit = false;

        for a in &mut self.accounts {
            if a.state == SessionState::Offline {
                continue;
            }
            let map = maps.get_or_default(a.auto.map_id);
            if a.auto.enabled {
                if a.auto.auto_attack {
                    let hit_wall = a.body.step(&map, a.body.dir, false);
                    if hit_wall || a.body.x <= 72 || a.body.x >= map.px_width() - 72 {
                        a.body.dir = -a.body.dir;
                    }
                } else {
                    a.body.step(&map, 0, false);
                }

                // Every ~1s (10 ticks at 100ms) update HP/MP/Yen/Auto Pot
                if self.tick_counter % 10 == 0 {
                    a.hp = a.hp.saturating_sub(3).max(20);
                    a.mp = a.mp.saturating_sub(4).max(15);
                    if a.auto.auto_pot {
                        if a.hp < a.auto.hp_min {
                            a.hp = 100;
                        }
                        if a.mp < a.auto.mp_min {
                            a.mp = 100;
                        }
                    }
                    if a.auto.auto_attack {
                        a.yen += 42 + (self.tick_counter % 37);
                        a.kills += 1;
                        boss_hit = true;
                    } else if a.auto.auto_buff || a.auto.auto_party {
                        a.yen += 12;
                    }
                }
            } else {
                // Still settle gravity if standing idle
                a.body.step(&map, 0, false);
            }
        }

        if boss_hit && self.tick_counter % 10 == 0 {
            self.boss_hp = if self.boss_hp <= 12 { 100 } else { self.boss_hp - 12 };
        }
    }

    /// Execute a CLI / Socket command string and return a human-readable response.
    pub fn exec_cmd(&mut self, raw: &str) -> String {
        let parts: Vec<&str> = raw.split_whitespace().collect();
        if parts.is_empty() {
            return String::new();
        }
        match parts[0].to_lowercase().as_str() {
            "help" => "Lệnh: st | sel all | sel none | sel 1-5 | auto on | auto off | sync <hp> <mp> <map> <zone> | view <id> | hide | connect <id> <host:port> <user> <pass> [ver]".to_string(),
            "st" => {
                let mut lines = Vec::new();
                for a in &self.accounts {
                    let map_name = self
                        .maps
                        .get(a.auto.map_id)
                        .map(|m| m.name.as_str())
                        .unwrap_or("Map");
                    lines.push(format!(
                        "{} #{:02} {:12} [{}] {} K{} ({},{}) HP:{}%(<{}) MP:{}%(<{}) {}y",
                        if a.selected { "[x]" } else { "[ ]" },
                        a.id,
                        a.user,
                        if a.auto.enabled { "AUTO" } else { "IDLE" },
                        map_name,
                        a.auto.zone_id,
                        a.body.x,
                        a.body.y,
                        a.hp,
                        a.auto.hp_min,
                        a.mp,
                        a.auto.mp_min,
                        a.yen
                    ));
                }
                lines.join("\n")
            }
            "sel" => {
                if parts.get(1) == Some(&"all") {
                    self.select_all(true);
                    format!("Đã tích tất cả {} TK", self.accounts.len())
                } else if parts.get(1) == Some(&"none") {
                    self.select_all(false);
                    "Đã bỏ tích tất cả".to_string()
                } else if let Some(rng) = parts.get(1) {
                    if let Some((a, b)) = rng.split_once('-') {
                        let from = a.parse::<u32>().unwrap_or(1);
                        let to = b.parse::<u32>().unwrap_or(5);
                        self.select_range(from, to);
                        format!("Đã tích TK {}..{}", from, to)
                    } else if let Ok(id) = rng.parse::<u32>() {
                        self.select_range(id, id);
                        format!("Đã tích riêng TK #{}", id)
                    } else {
                        "Cú pháp: sel all | sel none | sel 1-5".to_string()
                    }
                } else {
                    "Cú pháp: sel all | sel none | sel 1-5".to_string()
                }
            }
            "auto" => {
                let turn_on = parts.get(1).copied().unwrap_or("on") != "off";
                let base_cfg = self
                    .accounts
                    .iter()
                    .find(|a| a.selected)
                    .map(|a| a.auto.clone())
                    .unwrap_or_default();
                let n = self.sync_auto_selected(base_cfg, turn_on);
                format!(
                    "Đã {} Auto đồng bộ cho {} TK đã tích",
                    if turn_on { "BẬT" } else { "TẮT" },
                    n
                )
            }
            "sync" => {
                let hp = parts.get(1).and_then(|s| s.parse::<u8>().ok()).unwrap_or(70);
                let mp = parts.get(2).and_then(|s| s.parse::<u8>().ok()).unwrap_or(50);
                let map = parts.get(3).and_then(|s| s.parse::<u16>().ok()).unwrap_or(10);
                let zone = parts.get(4).and_then(|s| s.parse::<u8>().ok()).unwrap_or(5);
                let mut cfg = AutoConfig::default();
                cfg.hp_min = hp.clamp(10, 95);
                cfg.mp_min = mp.clamp(10, 95);
                cfg.map_id = map;
                cfg.zone_id = zone.min(29);
                let n = self.sync_auto_selected(cfg, true);
                format!("Đã đồng bộ & BẬT Auto {} TK -> Map {} Khu {} (HP<{}% MP<{}%)", n, map, zone, hp, mp)
            }
            "view" => {
                if let Some(id) = parts.get(1).and_then(|s| s.parse::<u32>().ok()) {
                    self.set_viewed_account(Some(id));
                    format!("Đang mở cửa sổ xem TK #{}", id)
                } else {
                    "Cú pháp: view <id>".to_string()
                }
            }
            "hide" => {
                self.set_viewed_account(None);
                "Đã đóng cửa sổ game (toàn bộ TK tiếp tục chạy ẩn 0 FPS)".to_string()
            }
            _ => format!("Lệnh chưa rõ: '{}'. Gõ 'help' để xem danh sách.", raw),
        }
    }

    /// Serialize complete live state to JSON for SwiftUI FFI & Web/LAN UI.
    pub fn snapshot_json(&self) -> String {
        let mut out = String::with_capacity(4096);
        let online_cnt = self
            .accounts
            .iter()
            .filter(|a| a.state != SessionState::Offline)
            .count();
        let auto_cnt = self
            .accounts
            .iter()
            .filter(|a| a.state != SessionState::Offline && a.auto.enabled)
            .count();
        let sel_cnt = self.accounts.iter().filter(|a| a.selected).count();
        let total_yen: u64 = self.accounts.iter().map(|a| a.yen).sum();

        out.push_str("{");
        out.push_str(&format!("\"tick\":{},", self.tick_counter));
        out.push_str(&format!("\"online_count\":{},", online_cnt));
        out.push_str(&format!("\"auto_count\":{},", auto_cnt));
        out.push_str(&format!("\"selected_count\":{},", sel_cnt));
        out.push_str(&format!("\"total_yen\":{},", total_yen));
        out.push_str(&format!("\"boss_hp\":{},", self.boss_hp));
        out.push_str(&format!("\"dark_map\":{},", self.dark_map));
        match self.viewed_account_id {
            Some(v) => out.push_str(&format!("\"viewed_id\":{},", v)),
            None => out.push_str("\"viewed_id\":null,"),
        }

        out.push_str("\"accounts\":[");
        for (i, a) in self.accounts.iter().enumerate() {
            if i > 0 {
                out.push(',');
            }
            let map_name = self
                .maps
                .get(a.auto.map_id)
                .map(|m| m.name.as_str())
                .unwrap_or("Map");
            out.push_str(&format!(
                "{{\"id\":{},\"selected\":{},\"user\":\"{}\",\"char\":\"{}\",\"ver\":\"{}\",\"state\":\"{}\",\"lv\":{},\"hp\":{},\"mp\":{},\"yen\":{},\"kills\":{},\"x\":{},\"y\":{},\"dir\":{},\"on_ground\":{},\"head\":{},\"body\":{},\"leg\":{},\"sel_skill\":{},\"map_id\":{},\"map_name\":\"{}\",\"zone\":{},\"auto\":{},\"hp_min\":{},\"mp_min\":{},\"atk\":{},\"pot\":{},\"goback\":{},\"loot\":{},\"sell\":{},\"pt\":{},\"buff\":{},\"elite\":{},\"cave\":{},\"pk\":{},\"clone\":{},\"upgrade\":{},\"reconn\":{},\"note\":\"{}\",\"rx\":{}}}",
                a.id,
                a.selected,
                json_escape(&a.user),
                json_escape(&a.char_name),
                a.version.short_code(),
                a.state.as_str(),
                a.level,
                a.hp,
                a.mp,
                a.yen,
                a.kills,
                a.body.x,
                a.body.y,
                a.body.dir,
                a.body.on_ground,
                a.head_style,
                a.body_style,
                a.leg_style,
                a.sel_skill,
                a.auto.map_id,
                json_escape(map_name),
                a.auto.zone_id,
                a.auto.enabled,
                a.auto.hp_min,
                a.auto.mp_min,
                a.auto.auto_attack,
                a.auto.auto_pot,
                a.auto.auto_goback,
                a.auto.auto_loot,
                a.auto.auto_sell,
                a.auto.auto_party,
                a.auto.auto_buff,
                a.auto.auto_elite,
                a.auto.auto_cave,
                a.auto.auto_pk,
                a.auto.auto_clone,
                a.auto.auto_upgrade,
                a.auto.auto_reconnect,
                json_escape(&a.last_note),
                a.packets_rx
            ));
        }
        out.push_str("],\"logs\":[");
        let start = self.logs.len().saturating_sub(20);
        for (i, line) in self.logs.iter().skip(start).enumerate() {
            if i > 0 {
                out.push(',');
            }
            out.push('"');
            out.push_str(&json_escape(line));
            out.push('"');
        }
        out.push_str("]}");
        out
    }
}

/// Spawn a real TCP NSO login session on a background thread for one account.
pub fn spawn_live_tcp_session(
    shared: Arc<Mutex<AccountManager>>,
    account_id: u32,
    host: String,
    port: u16,
    user: String,
    pass: String,
    char_name: String,
    version: ProtocolVersion,
) {
    thread::spawn(move || {
        {
            if let Ok(mut mgr) = shared.lock() {
                if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                    a.server_host = host.clone();
                    a.server_port = port;
                    a.user = user.clone();
                    a.pass = pass.clone();
                    a.version = version;
                    a.state = SessionState::Connecting;
                    a.last_note = format!("Đang kết nối {}:{}...", host, port);
                }
                mgr.push_log(format!(
                    "[TCP #{}] Kết nối {}:{} (v{})...",
                    account_id,
                    host,
                    port,
                    version.short_code()
                ));
            }
        }

        match NsoTcpClient::connect_and_handshake(&host, port, 8000) {
            Ok(mut client) => {
                let _ = client.send(&build_client_info(version));
                let _ = client.send(&build_login(&user, &pass, version, "ios_qltk_01", 1));
                if !char_name.is_empty() {
                    let _ = client.send(&build_select_char(&char_name));
                }
                if let Ok(mut mgr) = shared.lock() {
                    if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                        a.state = SessionState::OnlineTcp;
                        a.last_note = format!("TCP OK {}:{}", host, port);
                    }
                    mgr.push_log(format!(
                        "[TCP #{}] Handshake XOR -27 & gửi Login v{} thành công!",
                        account_id,
                        version.short_code()
                    ));
                }

                // Live packet pump loop
                let mut last_zone = 255u8;
                let mut tick = 0u64;
                loop {
                    tick += 1;
                    let (still_live, cur_x, cur_y, cur_zone) = {
                        let Ok(mgr) = shared.lock() else { break };
                        match mgr.accounts.iter().find(|x| x.id == account_id) {
                            Some(a) if a.state == SessionState::OnlineTcp => {
                                (true, a.body.x as i16, a.body.y as i16, a.auto.zone_id)
                            }
                            _ => (false, 0, 0, 0),
                        }
                    };
                    if !still_live {
                        break;
                    }
                    if cur_zone != last_zone {
                        last_zone = cur_zone;
                        let _ = client.send(&build_change_zone(cur_zone));
                    }
                    if tick % 8 == 0 {
                        let _ = client.send(&build_move(cur_x, cur_y));
                    }
                    match client.try_recv() {
                        Ok(Some(_msg)) => {
                            if let Ok(mut mgr) = shared.lock() {
                                if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                                    a.packets_rx += 1;
                                }
                            }
                        }
                        Ok(None) => thread::sleep(Duration::from_millis(40)),
                        Err(e) => {
                            if let Ok(mut mgr) = shared.lock() {
                                if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                                    a.state = SessionState::Offline;
                                    a.last_note = format!("Mất kết nối TCP: {}", e);
                                }
                                mgr.push_log(format!("[TCP #{}] Ngắt kết nối: {}", account_id, e));
                            }
                            break;
                        }
                    }
                }
            }
            Err(e) => {
                if let Ok(mut mgr) = shared.lock() {
                    if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                        a.state = SessionState::HeadlessSim;
                        a.last_note = format!("Không kết nối được {}:{} ({})", host, port, e);
                    }
                    mgr.push_log(format!("[TCP #{}] Lỗi kết nối {}:{} -> {}", account_id, host, port, e));
                }
            }
        }
    });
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn test_sync_10_accounts_and_headless_tick() {
        let maps_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join("assets").join("maps");
        let mut mgr = AccountManager::new(&maps_dir);
        assert_eq!(mgr.accounts.len(), 10);

        // Sync all 10 checked accounts to Làng Tone (Map 22) Zone 7, HP<75%, MP<55%
        let mut cfg = AutoConfig::default();
        cfg.hp_min = 75;
        cfg.mp_min = 55;
        cfg.map_id = 22;
        cfg.zone_id = 7;
        cfg.auto_buff = true;
        let synced = mgr.sync_auto_selected(cfg, true);
        assert_eq!(synced, 10);
        for a in &mgr.accounts {
            assert!(a.auto.enabled);
            assert_eq!(a.auto.map_id, 22);
            assert_eq!(a.auto.zone_id, 7);
            assert_eq!(a.auto.hp_min, 75);
            assert_eq!(a.auto.mp_min, 55);
            assert_eq!(a.body.y, 9 * 24, "Every account must spawn cleanly on Làng Tone floor");
        }

        // Close UI window -> accounts MUST keep ticking and earning Yen while headless!
        mgr.set_viewed_account(None);
        assert_eq!(mgr.viewed_account_id, None);
        let yen_before: u64 = mgr.accounts.iter().map(|a| a.yen).sum();
        for _ in 0..15 {
            mgr.step_tick();
        }
        let yen_after: u64 = mgr.accounts.iter().map(|a| a.yen).sum();
        assert!(yen_after > yen_before, "Headless accounts must continue running when window is closed");
    }
}
