//! Multi-instance NSO Account Manager v0.2 (zero global statics per account).
//! Includes live NSO TCP login + MAP_INFO/ALERT/CHAT parsing, real Class_cs terrain physics,
//! synced multi-account AutoConfig, and rich World Entities (Mobs, NPCs, Effects, Damage Popups).

use std::collections::VecDeque;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::protocol::{
    build_change_zone, build_chat, build_client_info, build_login, build_move, build_select_char,
    parse_char_list, parse_map_info, NsoReader, NsoTcpClient, ProtocolVersion, CMD_ALERT_DIALOG,
    CMD_CHAT_MAP, CMD_MAP_INFO, CMD_NOT_MAP,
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
pub struct WorldMob {
    pub id: i32,
    pub name: String,
    pub level: u8,
    pub hp: i32,
    pub max_hp: i32,
    pub x: i32,
    pub y: i32,
    pub home_x: i32,
    pub dir: i8,
    pub is_boss: bool,
    pub boss_kind: u8, // 0=del9 (Cửu Vĩ), 1=del5 (Ngũ Vĩ)
    pub hit_tick: u8,
}

#[derive(Debug, Clone)]
pub struct WorldNpc {
    pub name: String,
    pub x: i32,
    pub y: i32,
    pub head_kind: u8, // 4=master, 5=farmer
}

#[derive(Debug, Clone)]
pub struct WorldEffect {
    pub kind: u8, // 0=crescent, 1=ice, 2=fire, 3=tornado, 4=chakra
    pub x: i32,
    pub y: i32,
    pub life: u8,
}

#[derive(Debug, Clone)]
pub struct FloatingDmg {
    pub x: i32,
    pub y: i32,
    pub txt: String,
    pub is_heal: bool,
    pub life: u8,
}

#[derive(Debug, Clone)]
pub struct AccountSession {
    pub id: u32,
    pub selected: bool,
    pub user: String,
    pub pass: String,
    pub char_name: String,
    pub server_name: String,
    pub server_host: String,
    pub server_port: u16,
    pub server_type: u8,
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
    pub target_mob_idx: usize,
    pub attack_tick: u8,
    pub body: PhysicsBody,
    pub auto: AutoConfig,
    pub map_title_override: Option<String>,
    pub mobs: Vec<WorldMob>,
    pub npcs: Vec<WorldNpc>,
    pub effects: Vec<WorldEffect>,
    pub dmgs: Vec<FloatingDmg>,
    pub pending_chat: Option<String>,
    pub last_chat: String,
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
        mgr.push_log("[CORE v0.2] Khởi tạo NSOVTIDOL Multi-Instance Core + 161 bản đồ thật + 10 TK đồng bộ");
        mgr
    }

    fn populate_local_world(&self, map_id: u16) -> (Vec<WorldMob>, Vec<WorldNpc>) {
        let map = self.maps.get_or_default(map_id);
        let cx = map.default_spawn_x();
        let npc_x = (cx - 70).clamp(64, map.px_width() - 64);
        let npc_y = map.find_street_spawn_y(npc_x);
        let npcs = vec![
            WorldNpc {
                name: if map_id == 1 { "Thầy Kazeto".into() } else { "Trưởng Làng".into() },
                x: npc_x,
                y: npc_y,
                head_kind: 4,
            },
            WorldNpc {
                name: "Goosho".into(),
                x: (cx - 135).clamp(64, map.px_width() - 64),
                y: map.find_street_spawn_y((cx - 135).clamp(64, map.px_width() - 64)),
                head_kind: 5,
            },
        ];

        let boss_kind = if map_id == 22 || map_id == 1 { 1 } else { 0 };
        let mob_specs: &[(i32, &str, u8, bool)] = &[
            (cx + 160, if boss_kind == 0 { "Cửu Vĩ Hồ (Boss)" } else { "Ngũ Vĩ Bạch Hồ" }, 85, true),
            (cx + 250, "Quái Rừng Tinh Anh", 72, false),
            (cx + 95, "Hồ Ly Lửa", 68, false),
        ];
        let mut mobs = Vec::new();
        for (i, &(mx, mname, mlv, is_b)) in mob_specs.iter().enumerate() {
            let clamped = mx.clamp(96, map.px_width() - 96);
            let my = map.find_street_spawn_y(clamped);
            let max_hp = if is_b { 24000 } else { 9500 };
            mobs.push(WorldMob {
                id: i as i32,
                name: mname.to_string(),
                level: mlv,
                hp: max_hp,
                max_hp,
                x: clamped,
                y: my,
                home_x: clamped,
                dir: if i % 2 == 0 { -1 } else { 1 },
                is_boss: is_b,
                boss_kind: if is_b { boss_kind } else { 1 - boss_kind },
                hit_tick: 0,
            });
        }
        (mobs, npcs)
    }

    fn seed_default_10_accounts(&mut self) {
        let map = self.maps.get_or_default(10);
        let (base_mobs, base_npcs) = self.populate_local_world(10);
        for i in 0..10u32 {
            let id = self.next_id;
            self.next_id += 1;
            let px = 340 + ((i as i32) % 6) * 24;
            let py = map.find_street_spawn_y(px);
            let auto = AutoConfig::default();
            self.accounts.push(AccountSession {
                id,
                selected: true,
                user: format!("nso_acc_{:02}", id),
                pass: String::new(),
                char_name: format!("NinjaPro{:02}", id),
                server_name: "Demo Local".to_string(),
                server_host: String::new(),
                server_port: 14444,
                server_type: 0,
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
                target_mob_idx: 0,
                attack_tick: 0,
                body: PhysicsBody {
                    x: px,
                    y: py,
                    vx: 0,
                    vy: 0,
                    dir: 1,
                    on_ground: true,
                },
                auto,
                map_title_override: None,
                mobs: base_mobs.clone(),
                npcs: base_npcs.clone(),
                effects: Vec::new(),
                dmgs: Vec::new(),
                pending_chat: None,
                last_chat: "Sẵn sàng (Bấm + Thêm để đăng nhập SV thật)".to_string(),
                last_note: "Chạy Auto ẩn đúng địa hình".to_string(),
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

    pub fn add_account(
        &mut self,
        user: String,
        pass: String,
        char_name: String,
        server_name: String,
        host: String,
        port: u16,
        server_type: u8,
        version: ProtocolVersion,
    ) -> u32 {
        let id = self.next_id;
        self.next_id += 1;
        let map = self.maps.get_or_default(10);
        let (mobs, npcs) = self.populate_local_world(10);
        let px = map.default_spawn_x();
        let py = map.find_street_spawn_y(px);
        let disp_char = if char_name.trim().is_empty() {
            user.chars().take(12).collect()
        } else {
            char_name
        };
        self.accounts.push(AccountSession {
            id,
            selected: true,
            user: user.clone(),
            pass,
            char_name: disp_char,
            server_name: server_name.clone(),
            server_host: host,
            server_port: port,
            server_type,
            version,
            state: SessionState::HeadlessSim,
            level: 1,
            hp: 100,
            mp: 100,
            yen: 0,
            kills: 0,
            head_style: (id % 4) as u8,
            body_style: (id % 2) as u8,
            leg_style: (id % 3) as u8,
            sel_skill: 0,
            target_mob_idx: 0,
            attack_tick: 0,
            body: PhysicsBody { x: px, y: py, vx: 0, vy: 0, dir: 1, on_ground: true },
            auto: AutoConfig::default(),
            map_title_override: None,
            mobs,
            npcs,
            effects: Vec::new(),
            dmgs: Vec::new(),
            pending_chat: None,
            last_chat: format!("Đã thêm TK {} ({})", user, server_name),
            last_note: format!("Server {}", server_name),
            packets_rx: 0,
        });
        self.push_log(format!("[QLTK] Thêm TK #{} {} ({})", id, user, server_name));
        id
    }

    pub fn disconnect_account(&mut self, id: u32) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.state = SessionState::Offline;
            a.auto.enabled = false;
            a.last_note = "Đã ngắt kết nối".to_string();
        }
        self.push_log(format!("[#{}] Đã dừng & ngắt kết nối", id));
    }

    /// Apply identical AutoConfig to ALL checked accounts (`selected == true`) and toggle them in sync!
    pub fn sync_auto_selected(&mut self, cfg: AutoConfig, turn_on: bool) -> usize {
        let map = self.maps.get_or_default(cfg.map_id);
        let (new_mobs, new_npcs) = self.populate_local_world(cfg.map_id);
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
                if map_changed && a.state != SessionState::OnlineTcp {
                    let spawn_x = (map.default_spawn_x() + ((idx as i32) % 5) * 18)
                        .clamp(72, map.px_width() - 72);
                    let spawn_y = map.find_street_spawn_y(spawn_x);
                    a.body.x = spawn_x;
                    a.body.y = spawn_y;
                    a.body.vy = 0;
                    a.body.on_ground = true;
                    a.mobs = new_mobs.clone();
                    a.npcs = new_npcs.clone();
                    a.map_title_override = None;
                }
                a.last_note = format!(
                    "Đồng bộ {} K{} (HP<{}% MP<{}%)",
                    map.name, cfg.zone_id, cfg.hp_min, cfg.mp_min
                );
            } else {
                a.auto.enabled = false;
                a.last_note = "Auto: TẮT (Đứng yên giữ kết nối)".to_string();
            }
        }
        if turn_on {
            self.push_log(format!(
                "[ĐỒNG BỘ {} TK] BẬT AUTO -> {} K{} · HP<{}% MP<{}%",
                count, map.name, cfg.zone_id, cfg.hp_min, cfg.mp_min
            ));
        } else {
            self.push_log(format!("[ĐỒNG BỘ {} TK] Đã TẮT Auto đồng loạt", count));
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
                let msg = format!("[UI] Mở cửa sổ game -> #{} {} (Map {})", a.id, a.user, a.auto.map_id);
                self.push_log(msg);
            }
        } else if self.viewed_account_id.is_some() {
            self.viewed_account_id = None;
            self.push_log("[UI] Đóng cửa sổ game — toàn bộ TK tiếp tục chạy ẩn (GPU 0 FPS)");
        }
    }

    pub fn queue_chat(&mut self, id: u32, text: String) {
        if text.trim().is_empty() {
            return;
        }
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.last_chat = format!("{}: {}", a.char_name, text);
            a.pending_chat = Some(text.clone());
        }
        self.push_log(format!("[CHAT #{}] {}", id, text));
    }

    pub fn cast_skill_on_account(a: &mut AccountSession, skill_idx: u8) {
        a.sel_skill = skill_idx % 5;
        a.attack_tick = 8;
        if a.sel_skill == 4 {
            // Quạt Buff
            a.hp = (a.hp + 18).min(100);
            a.effects.push(WorldEffect { kind: 4, x: a.body.x, y: a.body.y - 24, life: 14 });
            a.dmgs.push(FloatingDmg { x: a.body.x, y: a.body.y - 46, txt: "+1800 HP".into(), is_heal: true, life: 16 });
            return;
        }
        if a.mobs.is_empty() {
            return;
        }
        let idx = a.target_mob_idx % a.mobs.len();
        let mob = &mut a.mobs[idx];
        a.body.dir = if mob.x >= a.body.x { 1 } else { -1 };
        let dmg = 2100 + ((a.yen as i32 + mob.x) % 1400).abs();
        mob.hp -= dmg;
        mob.hit_tick = 6;
        a.effects.push(WorldEffect { kind: a.sel_skill, x: mob.x, y: mob.y - 24, life: 12 });
        a.dmgs.push(FloatingDmg { x: mob.x, y: mob.y - 48, txt: format!("-{}", dmg), is_heal: false, life: 16 });
        if mob.hp <= 0 {
            mob.hp = mob.max_hp;
            a.kills += 1;
            a.yen += if mob.is_boss { 450 } else { 140 };
            a.dmgs.push(FloatingDmg {
                x: mob.x,
                y: mob.y - 62,
                txt: format!("+{} Yên", if mob.is_boss { 450 } else { 140 }),
                is_heal: true,
                life: 18,
            });
        }
    }

    pub fn control_viewed(&mut self, action: &str, arg: i32) {
        let Some(vid) = self.viewed_account_id else { return };
        let Some(idx) = self.accounts.iter().position(|a| a.id == vid) else { return };
        let map = self.maps.get_or_default(self.accounts[idx].auto.map_id);
        let a = &mut self.accounts[idx];
        match action {
            "left" => {
                for _ in 0..3 {
                    a.body.step(&map, -1, false);
                }
            }
            "right" => {
                for _ in 0..3 {
                    a.body.step(&map, 1, false);
                }
            }
            "jump" => {
                a.body.step(&map, a.body.dir, true);
            }
            "skill" => {
                Self::cast_skill_on_account(a, arg.clamp(0, 4) as u8);
            }
            "focus" => {
                if !a.mobs.is_empty() {
                    a.target_mob_idx = (a.target_mob_idx + 1) % a.mobs.len();
                }
            }
            "zone" => {
                a.auto.zone_id = (a.auto.zone_id + 1) % 20;
                a.last_chat = format!("Đã chuyển sang Khu {}", a.auto.zone_id);
            }
            "hp_pot" => {
                a.hp = 100;
                a.dmgs.push(FloatingDmg { x: a.body.x, y: a.body.y - 48, txt: "+HP 100%".into(), is_heal: true, life: 15 });
            }
            "mp_pot" => {
                a.mp = 100;
                a.dmgs.push(FloatingDmg { x: a.body.x, y: a.body.y - 48, txt: "+MP 100%".into(), is_heal: true, life: 15 });
            }
            _ => {}
        }
    }

    pub fn bulk_import(&mut self, text: &str) -> usize {
        let mut added = 0usize;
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
            let char_name = parts.get(4).copied().unwrap_or("").to_string();
            let sv_name = if host.is_empty() { "Demo Local".to_string() } else { format!("{}:{}", host, port) };
            self.add_account(user.to_string(), pass, char_name, sv_name, host, port, 0, ver);
            added += 1;
        }
        added
    }

    /// Real physics + combat + headless auto tick (runs at 10Hz even when UI window is closed!).
    pub fn step_tick(&mut self) {
        self.tick_counter += 1;
        let maps = &self.maps;

        for a in &mut self.accounts {
            if a.state == SessionState::Offline {
                continue;
            }
            let map = maps.get_or_default(a.auto.map_id);
            if a.attack_tick > 0 {
                a.attack_tick -= 1;
            }

            // Decay visual effects & floating damage numbers
            a.effects.retain_mut(|e| {
                if e.life > 0 { e.life -= 1; }
                e.life > 0
            });
            a.dmgs.retain_mut(|d| {
                d.y -= 2;
                if d.life > 0 { d.life -= 1; }
                d.life > 0
            });

            // Gently patrol local mobs along their home zone
            for mob in &mut a.mobs {
                if mob.hit_tick > 0 { mob.hit_tick -= 1; }
                if a.state != SessionState::OnlineTcp && self.tick_counter % 2 == 0 {
                    mob.x += (mob.dir as i32) * 2;
                    if mob.x < mob.home_x - 36 { mob.dir = 1; }
                    if mob.x > mob.home_x + 36 { mob.dir = -1; }
                    mob.y = map.find_street_spawn_y(mob.x);
                }
            }

            if a.auto.enabled {
                if a.auto.auto_attack && !a.mobs.is_empty() {
                    // Move toward locked target mob along REAL terrain physics!
                    let tidx = a.target_mob_idx % a.mobs.len();
                    let tx = a.mobs[tidx].x;
                    let dist = tx - a.body.x;
                    if dist.abs() > 48 {
                        let dir = if dist > 0 { 1 } else { -1 };
                        let hit_wall = a.body.step(&map, dir, false);
                        if hit_wall {
                            a.body.step(&map, dir, true);
                        }
                    } else {
                        a.body.dir = if dist >= 0 { 1 } else { -1 };
                        a.body.step(&map, 0, false);
                        if self.tick_counter % 9 == 0 {
                            Self::cast_skill_on_account(a, a.sel_skill);
                        }
                    }
                } else if a.auto.auto_buff && self.tick_counter % 15 == 0 {
                    a.body.step(&map, 0, false);
                    Self::cast_skill_on_account(a, 4);
                } else {
                    a.body.step(&map, 0, false);
                }

                // Every ~1s update HP/MP & Auto Pot
                if self.tick_counter % 10 == 0 {
                    a.hp = a.hp.saturating_sub(3).max(20);
                    a.mp = a.mp.saturating_sub(4).max(15);
                    if a.auto.auto_pot {
                        if a.hp < a.auto.hp_min { a.hp = 100; }
                        if a.mp < a.auto.mp_min { a.mp = 100; }
                    }
                    if a.auto.auto_attack {
                        a.yen += 32 + (self.tick_counter % 29);
                    }
                }
            } else {
                a.body.step(&map, 0, false);
            }
        }
    }

    pub fn exec_cmd(&mut self, raw: &str) -> String {
        let parts: Vec<&str> = raw.split_whitespace().collect();
        if parts.is_empty() { return String::new(); }
        match parts[0].to_lowercase().as_str() {
            "help" => "Lệnh: st | sel all | sel none | sel 1-5 | auto on | auto off | sync <hp> <mp> <map> <zone> | view <id> | hide | connect <id> <host:port> <user> <pass> [ver]".to_string(),
            "st" => self.accounts.iter().map(|a| {
                let mname = a.map_title_override.as_deref()
                    .or_else(|| self.maps.get(a.auto.map_id).map(|m| m.name.as_str()))
                    .unwrap_or("Map");
                format!(
                    "{} #{:02} {:12} [{}|{}] {} K{} ({},{}) HP:{}% MP:{}% {}y",
                    if a.selected { "[x]" } else { "[ ]" },
                    a.id, a.user, a.state.as_str(),
                    if a.auto.enabled { "AUTO" } else { "IDLE" },
                    mname, a.auto.zone_id, a.body.x, a.body.y, a.hp, a.mp, a.yen
                )
            }).collect::<Vec<_>>().join("\n"),
            "sel" => match parts.get(1).copied() {
                Some("all") => { self.select_all(true); format!("Đã tích tất cả {} TK", self.accounts.len()) }
                Some("none") => { self.select_all(false); "Đã bỏ tích tất cả".to_string() }
                Some(rng) => {
                    if let Some((a, b)) = rng.split_once('-') {
                        let f = a.parse::<u32>().unwrap_or(1);
                        let t = b.parse::<u32>().unwrap_or(5);
                        self.select_range(f, t);
                        format!("Đã tích TK {}..{}", f, t)
                    } else if let Ok(id) = rng.parse::<u32>() {
                        self.select_range(id, id);
                        format!("Đã tích riêng TK #{}", id)
                    } else { "Cú pháp: sel all | sel none | sel 1-5".into() }
                }
                None => "Cú pháp: sel all | sel none | sel 1-5".into(),
            },
            "auto" => {
                let turn_on = parts.get(1).copied().unwrap_or("on") != "off";
                let base_cfg = self.accounts.iter().find(|a| a.selected).map(|a| a.auto.clone()).unwrap_or_default();
                let n = self.sync_auto_selected(base_cfg, turn_on);
                format!("Đã {} Auto đồng bộ {} TK", if turn_on { "BẬT" } else { "TẮT" }, n)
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
                format!("Đồng bộ {} TK -> Map {} Khu {} (HP<{}% MP<{}%)", n, map, zone, hp, mp)
            }
            "view" => match parts.get(1).and_then(|s| s.parse::<u32>().ok()) {
                Some(id) => { self.set_viewed_account(Some(id)); format!("Mở cửa sổ xem TK #{}", id) }
                None => "Cú pháp: view <id>".into(),
            },
            "hide" => { self.set_viewed_account(None); "Đã đóng cửa sổ game (chạy ẩn 0 FPS)".into() }
            _ => format!("Lệnh chưa rõ: '{}'. Gõ 'help'.", raw),
        }
    }

    pub fn snapshot_json(&self) -> String {
        let mut out = String::with_capacity(8192);
        let online_cnt = self.accounts.iter().filter(|a| a.state != SessionState::Offline).count();
        let auto_cnt = self.accounts.iter().filter(|a| a.state != SessionState::Offline && a.auto.enabled).count();
        let sel_cnt = self.accounts.iter().filter(|a| a.selected).count();
        let total_yen: u64 = self.accounts.iter().map(|a| a.yen).sum();

        out.push('{');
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

        // Emit world entities ONLY for the currently viewed account (keeps payload tiny & fast!)
        if let Some(va) = self.viewed_account_id.and_then(|vid| self.accounts.iter().find(|a| a.id == vid)) {
            let tile_id = self.maps.get(va.auto.map_id).map(|m| m.tile_id).unwrap_or(1);
            out.push_str(&format!("\"viewed_tile_id\":{},", tile_id));
            out.push_str(&format!("\"viewed_target_idx\":{},", va.target_mob_idx));
            out.push_str(&format!("\"viewed_chat\":\"{}\",", json_escape(&va.last_chat)));

            out.push_str("\"mobs\":[");
            for (i, m) in va.mobs.iter().enumerate() {
                if i > 0 { out.push(','); }
                out.push_str(&format!(
                    "{{\"id\":{},\"name\":\"{}\",\"lv\":{},\"hp\":{},\"max_hp\":{},\"x\":{},\"y\":{},\"dir\":{},\"is_boss\":{},\"boss_kind\":{},\"hit\":{}}}",
                    m.id, json_escape(&m.name), m.level, m.hp, m.max_hp, m.x, m.y, m.dir, m.is_boss, m.boss_kind, m.hit_tick
                ));
            }
            out.push_str("],\"npcs\":[");
            for (i, n) in va.npcs.iter().enumerate() {
                if i > 0 { out.push(','); }
                out.push_str(&format!(
                    "{{\"name\":\"{}\",\"x\":{},\"y\":{},\"head\":{}}}",
                    json_escape(&n.name), n.x, n.y, n.head_kind
                ));
            }
            out.push_str("],\"effects\":[");
            for (i, e) in va.effects.iter().enumerate() {
                if i > 0 { out.push(','); }
                out.push_str(&format!("{{\"kind\":{},\"x\":{},\"y\":{},\"life\":{}}}", e.kind, e.x, e.y, e.life));
            }
            out.push_str("],\"dmgs\":[");
            for (i, d) in va.dmgs.iter().enumerate() {
                if i > 0 { out.push(','); }
                out.push_str(&format!(
                    "{{\"x\":{},\"y\":{},\"txt\":\"{}\",\"heal\":{},\"life\":{}}}",
                    d.x, d.y, json_escape(&d.txt), d.is_heal, d.life
                ));
            }
            out.push_str("],");
        } else {
            out.push_str("\"viewed_tile_id\":1,\"viewed_target_idx\":0,\"viewed_chat\":\"\",\"mobs\":[],\"npcs\":[],\"effects\":[],\"dmgs\":[],");
        }

        out.push_str("\"accounts\":[");
        for (i, a) in self.accounts.iter().enumerate() {
            if i > 0 { out.push(','); }
            let map_name = a.map_title_override.as_deref()
                .or_else(|| self.maps.get(a.auto.map_id).map(|m| m.name.as_str()))
                .unwrap_or("Map");
            out.push_str(&format!(
                "{{\"id\":{},\"selected\":{},\"user\":\"{}\",\"char\":\"{}\",\"server\":\"{}\",\"ver\":\"{}\",\"state\":\"{}\",\"lv\":{},\"hp\":{},\"mp\":{},\"yen\":{},\"kills\":{},\"x\":{},\"y\":{},\"dir\":{},\"on_ground\":{},\"atk_tick\":{},\"head\":{},\"body\":{},\"leg\":{},\"sel_skill\":{},\"map_id\":{},\"map_name\":\"{}\",\"zone\":{},\"auto\":{},\"hp_min\":{},\"mp_min\":{},\"atk\":{},\"pot\":{},\"goback\":{},\"loot\":{},\"sell\":{},\"pt\":{},\"buff\":{},\"elite\":{},\"cave\":{},\"pk\":{},\"clone\":{},\"upgrade\":{},\"reconn\":{},\"note\":\"{}\",\"rx\":{}}}",
                a.id, a.selected, json_escape(&a.user), json_escape(&a.char_name),
                json_escape(&a.server_name), a.version.short_code(), a.state.as_str(),
                a.level, a.hp, a.mp, a.yen, a.kills, a.body.x, a.body.y, a.body.dir,
                a.body.on_ground, a.attack_tick, a.head_style, a.body_style, a.leg_style,
                a.sel_skill, a.auto.map_id, json_escape(map_name), a.auto.zone_id,
                a.auto.enabled, a.auto.hp_min, a.auto.mp_min, a.auto.auto_attack,
                a.auto.auto_pot, a.auto.auto_goback, a.auto.auto_loot, a.auto.auto_sell,
                a.auto.auto_party, a.auto.auto_buff, a.auto.auto_elite, a.auto.auto_cave,
                a.auto.auto_pk, a.auto.auto_clone, a.auto.auto_upgrade, a.auto.auto_reconnect,
                json_escape(&a.last_note), a.packets_rx
            ));
        }
        out.push_str("],\"logs\":[");
        let start = self.logs.len().saturating_sub(25);
        for (i, line) in self.logs.iter().skip(start).enumerate() {
            if i > 0 { out.push(','); }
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
    server_type: u8,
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
                    a.server_type = server_type;
                    a.user = user.clone();
                    a.pass = pass.clone();
                    a.version = version;
                    a.state = SessionState::Connecting;
                    a.last_note = format!("Đang kết nối {}:{}...", host, port);
                }
                mgr.push_log(format!("[TCP #{}] Kết nối {}:{} (v{})...", account_id, host, port, version.short_code()));
            }
        }

        match NsoTcpClient::connect_and_handshake(&host, port, 8000) {
            Ok(mut client) => {
                let _ = client.send(&build_client_info(version));
                let _ = client.send(&build_login(&user, &pass, version, "ios_qltk_02", server_type));
                if !char_name.is_empty() {
                    let _ = client.send(&build_select_char(&char_name));
                }
                if let Ok(mut mgr) = shared.lock() {
                    if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                        a.state = SessionState::OnlineTcp;
                        a.last_note = format!("TCP OK {}:{}", host, port);
                    }
                    mgr.push_log(format!("[TCP #{}] Handshake XOR -27 & gửi Login v{} OK!", account_id, version.short_code()));
                }

                let mut last_zone = 255u8;
                let mut entered_map = false;
                let mut tick = 0u64;
                loop {
                    tick += 1;
                    let (still_live, cur_x, cur_y, cur_zone, chat_out) = {
                        let Ok(mut mgr) = shared.lock() else { break };
                        match mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                            Some(a) if a.state == SessionState::OnlineTcp => {
                                (true, a.body.x as i16, a.body.y as i16, a.auto.zone_id, a.pending_chat.take())
                            }
                            _ => (false, 0, 0, 0, None),
                        }
                    };
                    if !still_live { break; }
                    if entered_map {
                        if let Some(cmsg) = chat_out {
                            let _ = client.send(&build_chat(&cmsg));
                        }
                        if cur_zone != last_zone {
                            last_zone = cur_zone;
                            let _ = client.send(&build_change_zone(cur_zone));
                        }
                        if tick % 10 == 0 {
                            let _ = client.send(&build_move(cur_x, cur_y));
                        }
                    }
                    match client.try_recv() {
                        Ok(Some(msg)) => {
                            let mut auto_select_char: Option<String> = None;
                            if let Ok(mut mgr) = shared.lock() {
                                let mut server_log: Option<String> = None;
                                if let Some(a) = mgr.accounts.iter_mut().find(|x| x.id == account_id) {
                                    a.packets_rx += 1;
                                    match msg.cmd {
                                        CMD_NOT_MAP => {
                                            if let Some(chars) = parse_char_list(&msg.payload) {
                                                if !chars.is_empty() {
                                                    let chosen = if !char_name.is_empty() {
                                                        chars.iter().find(|c| c.name.eq_ignore_ascii_case(&char_name)).unwrap_or(&chars[0])
                                                    } else {
                                                        &chars[0]
                                                    };
                                                    a.char_name = chosen.name.clone();
                                                    a.level = chosen.level as u16;
                                                    a.last_note = format!("Chọn NV {} (Lv.{})...", chosen.name, chosen.level);
                                                    auto_select_char = Some(chosen.name.clone());
                                                    let names: Vec<String> = chars.iter().map(|c| format!("{}[Lv{}]", c.name, c.level)).collect();
                                                    server_log = Some(format!("[SV #{}] Danh sách NV: {} -> Auto vào '{}'", account_id, names.join(", "), chosen.name));
                                                }
                                            }
                                        }
                                        CMD_ALERT_DIALOG => {
                                            let mut r = NsoReader::new(&msg.payload);
                                            if let Some(alert) = r.read_utf() {
                                                a.last_note = alert.clone();
                                                a.last_chat = format!("[Server] {}", alert);
                                                server_log = Some(format!("[SV #{}] {}", account_id, alert));
                                            }
                                        }
                                        CMD_CHAT_MAP => {
                                            let mut r = NsoReader::new(&msg.payload);
                                            let _cid = r.read_i32();
                                            if let Some(txt) = r.read_utf() {
                                                a.last_chat = txt.clone();
                                            }
                                        }
                                        CMD_MAP_INFO => {
                                            if let Some(info) = parse_map_info(&msg.payload, version == ProtocolVersion::V251) {
                                                entered_map = true;
                                                last_zone = a.auto.zone_id;
                                                a.body.x = info.player_x;
                                                a.body.y = info.player_y;
                                                if let Some(mname) = info.map_name {
                                                    a.map_title_override = Some(mname.clone());
                                                    a.last_note = format!("Online {} ({},{})", mname, info.player_x, info.player_y);
                                                    server_log = Some(format!("[SV #{}] Vào map: {} ({},{}) · {} quái · {} NPC", account_id, mname, info.player_x, info.player_y, info.mobs.len(), info.npcs.len()));
                                                }
                                                if !info.mobs.is_empty() {
                                                    a.mobs = info.mobs.into_iter().map(|m| WorldMob {
                                                        id: m.id,
                                                        name: if m.is_boss { format!("Boss #{}", m.template_id) } else { format!("Quái Lv.{}", m.level) },
                                                        level: m.level,
                                                        hp: m.hp,
                                                        max_hp: m.max_hp,
                                                        x: m.x,
                                                        y: m.y,
                                                        home_x: m.x,
                                                        dir: -1,
                                                        is_boss: m.is_boss,
                                                        boss_kind: (m.template_id.unsigned_abs() % 2) as u8,
                                                        hit_tick: 0,
                                                    }).collect();
                                                }
                                                if !info.npcs.is_empty() {
                                                    a.npcs = info.npcs.into_iter().map(|n| WorldNpc {
                                                        name: format!("NPC #{}", n.template_id),
                                                        x: n.x,
                                                        y: n.y,
                                                        head_kind: if n.template_id % 2 == 0 { 4 } else { 5 },
                                                    }).collect();
                                                }
                                            }
                                        }
                                        _ => {}
                                    }
                                }
                                if let Some(sl) = server_log {
                                    mgr.push_log(sl);
                                }
                            }
                            if let Some(cname) = auto_select_char {
                                let _ = client.send(&build_select_char(&cname));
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
                        a.last_note = format!("Lỗi kết nối {}:{} ({})", host, port, e);
                    }
                    mgr.push_log(format!("[TCP #{}] Lỗi {}:{} -> {}", account_id, host, port, e));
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

        let mut cfg = AutoConfig::default();
        cfg.hp_min = 75;
        cfg.mp_min = 55;
        cfg.map_id = 22;
        cfg.zone_id = 7;
        let synced = mgr.sync_auto_selected(cfg, true);
        assert_eq!(synced, 10);
        for a in &mgr.accounts {
            assert!(a.auto.enabled);
            assert_eq!(a.auto.map_id, 22);
            assert_eq!(a.auto.zone_id, 7);
            assert_eq!(a.body.y, 9 * 24, "Every account must spawn cleanly on Làng Tone floor");
        }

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
