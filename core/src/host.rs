//! Multi-Account HostRuntime & Real-Data Viewer Bridge (with GameDataDb + smooth 20Hz terrain controller).

use std::collections::{HashMap, VecDeque};
use std::path::Path;
use std::sync::{Arc, Mutex};

use crate::gamedata::{GameDataDb, SmallImgRect};
use crate::net::test_proxy_connection;
use crate::session::{spawn_session_thread, spawn_session_thread_with_delay};
use crate::shared::{
    json_escape, AccountRecord, GameplayConfig, Persistence, ProtocolVersion, ProxyEntry,
    ProxyKind, ServerEntry,
};
use crate::terrain::MapRegistry;
use crate::world::{LiveWorld, OutgoingAction, PendingInteract, SessionPhase};

pub const PREVIEW_ACCOUNT_ID: u32 = u32::MAX;

pub struct HostRuntime {
    pub persistence: Persistence,
    pub maps: MapRegistry,
    pub gamedata: GameDataDb,
    pub accounts: Vec<AccountRecord>,
    pub servers: Vec<ServerEntry>,
    pub proxies: Vec<ProxyEntry>,
    pub global_config: GameplayConfig,
    pub worlds: HashMap<u32, LiveWorld>,
    pub preview_world: LiveWorld,
    pub action_queues: HashMap<u32, Vec<OutgoingAction>>,
    pub session_gens: HashMap<u32, u64>,
    pub viewed_account_id: Option<u32>,
    pub gdl_mode: bool,
    pub ios_ui: crate::ios_renderer::IosRendererState,
    pub global_logs: VecDeque<String>,
    next_account_id: u32,
    next_server_id: u32,
    next_proxy_id: u32,
    next_gen: u64,
}

fn push_small_rect_json(o: &mut String, rect: Option<SmallImgRect>, img_id: i16, dx: i16, dy: i16) {
    if let Some(r) = rect {
        o.push_str(&format!(
            "{{\"id\":{},\"b\":{},\"x\":{},\"y\":{},\"w\":{},\"h\":{},\"dx\":{},\"dy\":{}}}",
            img_id, r.big_idx, r.x, r.y, r.w, r.h, dx, dy
        ));
    } else if img_id >= 0 {
        o.push_str(&format!(
            "{{\"id\":{},\"b\":-1,\"x\":0,\"y\":0,\"w\":0,\"h\":0,\"dx\":{},\"dy\":{}}}",
            img_id, dx, dy
        ));
    } else {
        o.push_str("null");
    }
}

/// Exact ALL 30 `Class_ev.ed[0..29]` (CharInfo) frames dumped directly from live `NSOVTIDOL-v1.0.18.jar`!
/// Each entry: [(slot, ox, oy); 4] for [Head, Leg, Body, Weapon].
/// 0..1=Stand, 2..6=Run, 7=Jump, 8..11=KhinhCong Somersault, 12=Fall, 13..20=Ground Attack, 21=Injured/Dead, 22..29=Air Attack!
pub(crate) const CHAR_INFO_FRAMES: [[(usize, i16, i16); 4]; 30] = [
    [(0, -10, 32), (1, -7, 7),   (1, -11, 15), (1, -9, 45)],  // 0: Stand 0
    [(0, -10, 33), (1, -7, 7),   (1, -11, 16), (1, -9, 46)],  // 1: Stand 1
    [(1, -10, 33), (2, -10, 11), (2, -9, 16),  (1, -12, 49)], // 2: Run 0
    [(1, -10, 32), (3, -11, 9),  (3, -11, 16), (1, -13, 47)], // 3: Run 1
    [(1, -10, 34), (4, -9, 9),   (4, -8, 16),  (1, -12, 47)], // 4: Run 2
    [(1, -10, 34), (5, -11, 11), (5, -10, 17), (1, -13, 49)], // 5: Run 3
    [(1, -10, 33), (6, -9, 9),   (6, -8, 16),  (1, -12, 47)], // 6: Run 4
    [(0, -9, 36),  (7, -5, 15),  (7, -10, 21), (1, -8, 49)],  // 7: Jump
    [(4, -13, 26), (0, 0, 0),    (0, 0, 0),    (0, 0, 0)],    // 8: Somersault 0
    [(5, -13, 25), (0, 0, 0),    (0, 0, 0),    (0, 0, 0)],    // 9: Somersault 1
    [(6, -12, 26), (0, 0, 0),    (0, 0, 0),    (0, 0, 0)],    // 10: Somersault 2
    [(7, -13, 25), (0, 0, 0),    (0, 0, 0),    (0, 0, 0)],    // 11: Somersault 3
    [(0, -9, 35),  (8, -4, 13),  (8, -14, 27), (1, -9, 49)],  // 12: Fall
    [(0, -9, 31),  (9, -11, 8),  (10, -10, 17),(0, 0, 0)],    // 13: Attack 0
    [(2, -7, 33),  (9, -11, 8),  (11, -8, 15), (0, 0, 0)],    // 14: Attack 1
    [(2, -8, 32),  (9, -11, 8),  (12, -8, 14), (0, 0, 0)],    // 15: Attack 2
    [(2, -7, 32),  (9, -11, 8),  (13, -12, 15),(0, 0, 0)],    // 16: Attack 3
    [(0, -11, 31), (9, -11, 8),  (14, -15, 18),(0, 0, 0)],    // 17: Attack 4
    [(2, -9, 32),  (9, -11, 8),  (15, -13, 19),(0, 0, 0)],    // 18: Attack 5
    [(2, -9, 31),  (9, -11, 8),  (16, -7, 22), (0, 0, 0)],    // 19: Attack 6
    [(2, -9, 32),  (9, -11, 8),  (17, -11, 18),(0, 0, 0)],    // 20: Attack 7
    [(3, -12, 34), (8, -4, 13),  (8, -15, 25), (1, -10, 46)], // 21: Injured / Dead
    [(0, -9, 32),  (8, -4, 9),   (10, -10, 18),(0, 0, 0)],    // 22: Air Attack 0
    [(2, -7, 34),  (8, -4, 9),   (11, -8, 16), (0, 0, 0)],    // 23: Air Attack 1
    [(2, -8, 33),  (8, -4, 9),   (12, -8, 15), (0, 0, 0)],    // 24: Air Attack 2
    [(2, -7, 33),  (8, -4, 9),   (13, -12, 16),(0, 0, 0)],    // 25: Air Attack 3
    [(0, -11, 32), (7, -5, 9),   (14, -15, 19),(0, 0, 0)],    // 26: Air Attack 4
    [(2, -9, 33),  (7, -5, 9),   (15, -13, 20),(0, 0, 0)],    // 27: Air Attack 5
    [(2, -9, 32),  (7, -5, 9),   (16, -7, 23), (0, 0, 0)],    // 28: Air Attack 6
    [(2, -9, 33),  (7, -5, 9),   (17, -11, 19),(0, 0, 0)],    // 29: Air Attack 7
];

fn push_part_set_json(o: &mut String, db: &GameDataDb, head: i16, body: i16, leg: i16, weapon: i16, cf_idx: usize) {
    let idx = cf_idx.min(CHAR_INFO_FRAMES.len() - 1);
    let cf = &CHAR_INFO_FRAMES[idx];
    let (sh, h_ox, h_oy) = cf[0];
    let (sl, l_ox, l_oy) = cf[1];
    let (sb, b_ox, b_oy) = cf[2];
    let (sw, w_ox, w_oy) = cf[3];
    let is_somersault = (8..=11).contains(&idx);
    o.push('{');
    o.push_str("\"h\":");
    if let Some((id, dx, dy, r)) = db.resolve_part_frame(head, sh) {
        push_small_rect_json(o, r, id, h_ox + dx as i16, -h_oy + dy as i16);
    } else { o.push_str("null"); }
    o.push_str(",\"b\":");
    if !is_somersault {
        if let Some((id, dx, dy, r)) = db.resolve_part_frame(body, sb) {
            push_small_rect_json(o, r, id, b_ox + dx as i16, -b_oy + dy as i16);
        } else { o.push_str("null"); }
    } else { o.push_str("null"); }
    o.push_str(",\"l\":");
    if !is_somersault {
        if let Some((id, dx, dy, r)) = db.resolve_part_frame(leg, sl) {
            push_small_rect_json(o, r, id, l_ox + dx as i16, -l_oy + dy as i16);
        } else { o.push_str("null"); }
    } else { o.push_str("null"); }
    o.push_str(",\"w\":");
    if !is_somersault && sw > 0 {
        if let Some((id, dx, dy, r)) = db.resolve_part_frame(weapon, sw) {
            push_small_rect_json(o, r, id, w_ox + dx as i16, -w_oy + dy as i16);
        } else { o.push_str("null"); }
    } else { o.push_str("null"); }
    o.push('}');
}

impl HostRuntime {
    pub fn new(assets_dir: &Path, data_dir: &Path) -> Self {
        let persistence = Persistence::new(data_dir);
        let maps = MapRegistry::load_from_dir(assets_dir);
        let gamedata = GameDataDb::load_from_cache(data_dir);
        let accounts = persistence.load_accounts();
        let servers = persistence.load_servers();
        let proxies = persistence.load_proxies();
        let global_config = persistence.load_global_config();

        let next_account_id = accounts.iter().map(|a| a.id).max().unwrap_or(0) + 1;
        let next_server_id = servers.iter().map(|s| s.id).max().unwrap_or(100) + 1;
        let next_proxy_id = proxies.iter().map(|p| p.id).max().unwrap_or(0) + 1;

        let mut worlds = HashMap::new();
        for a in &accounts {
            let mut w = LiveWorld::default();
            w.char_name = a.char_name.clone();
            worlds.insert(a.id, w);
        }

        let mut preview_world = LiveWorld::default();
        preview_world.char_name = "VTninjaPro".into();
        preview_world.level = 98;
        preview_world.hp = 10756;
        preview_world.max_hp = 10756;
        preview_world.mp = 8098;
        preview_world.max_mp = 8098;
        preview_world.is_map_preview = true;

        let mut rt = Self {
            persistence,
            maps,
            gamedata,
            accounts,
            servers,
            proxies,
            global_config,
            worlds,
            preview_world,
            action_queues: HashMap::new(),
            session_gens: HashMap::new(),
            viewed_account_id: None,
            gdl_mode: false,
            ios_ui: crate::ios_renderer::IosRendererState::default(),
            global_logs: VecDeque::with_capacity(80),
            next_account_id,
            next_server_id,
            next_proxy_id,
            next_gen: 1,
        };
        rt.push_global_log(format!(
            "[HOST] Sẵn sàng · {} TK · {} Server · {} Proxy · {} Map thật · {} SmallImg · {} Part",
            rt.accounts.len(), rt.servers.len(), rt.proxies.len(),
            rt.maps.len(), rt.gamedata.small_imgs.len(), rt.gamedata.parts.len()
        ));
        rt
    }

    pub fn push_global_log(&mut self, msg: String) {
        if self.global_logs.len() >= 80 { self.global_logs.pop_front(); }
        self.global_logs.push_back(msg);
    }

    pub fn session_gen(&self, account_id: u32) -> u64 {
        self.session_gens.get(&account_id).copied().unwrap_or(0)
    }

    pub fn set_world_error(&mut self, account_id: u32, err: String) {
        if let Some(w) = self.worlds.get_mut(&account_id) {
            w.reset_to_offline(err.clone(), SessionPhase::Error);
            w.push_log(format!("[ERR] {}", err));
        }
    }

    pub fn queue_action(&mut self, account_id: u32, act: OutgoingAction) {
        self.action_queues.entry(account_id).or_default().push(act);
    }

    pub fn drain_actions(&mut self, account_id: u32) -> Vec<OutgoingAction> {
        self.action_queues.remove(&account_id).unwrap_or_default()
    }

    // ======================= ACCOUNT CRUD =======================

    pub fn add_account(
        &mut self, user: String, pass: String, char_name: String,
        server_id: u32, version: ProtocolVersion, proxy_id: u32, group_name: String,
    ) -> u32 {
        let id = self.next_account_id;
        self.next_account_id += 1;
        let rec = AccountRecord {
            id, selected: false, user: user.clone(), pass, char_name: char_name.clone(),
            server_id, version, proxy_id, group_name, auto_enabled: true, config: self.global_config.clone(),
        };
        let mut w = LiveWorld::default();
        w.char_name = char_name;
        self.accounts.push(rec);
        self.worlds.insert(id, w);
        self.persistence.save_accounts(&self.accounts);
        self.push_global_log(format!("[TK] Đã thêm #{} {}", id, user));
        id
    }

    pub fn update_account(
        &mut self, id: u32, user: String, pass: String, char_name: String,
        server_id: u32, version: ProtocolVersion, proxy_id: u32, group_name: String,
    ) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.user = user;
            if !pass.is_empty() { a.pass = pass; }
            a.char_name = char_name;
            a.server_id = server_id;
            a.version = version;
            a.proxy_id = proxy_id;
            a.group_name = group_name;
            self.persistence.save_accounts(&self.accounts);
        }
    }

    pub fn delete_account(&mut self, id: u32) {
        self.stop_account(id);
        self.accounts.retain(|a| a.id != id);
        self.worlds.remove(&id);
        self.action_queues.remove(&id);
        if self.viewed_account_id == Some(id) { self.viewed_account_id = None; }
        self.persistence.save_accounts(&self.accounts);
        self.push_global_log(format!("[TK] Đã xóa #{}", id));
    }

    pub fn bulk_import_accounts(&mut self, raw: &str, default_server_id: u32, default_version: ProtocolVersion) -> u32 {
        let mut count = 0u32;
        for line in raw.lines() {
            let t = line.trim();
            if t.is_empty() || t.starts_with('#') { continue; }
            let sep = if t.contains('|') { '|' } else { ':' };
            let parts: Vec<&str> = t.split(sep).map(|s| s.trim()).collect();
            let user = parts.first().copied().unwrap_or("");
            if user.is_empty() { continue; }
            let pass = parts.get(1).copied().unwrap_or("").to_string();
            let char_name = parts.get(2).copied().unwrap_or("").to_string();
            let srv_id = parts.get(3).and_then(|s| s.parse::<u32>().ok()).unwrap_or(default_server_id);
            let ver = parts.get(4).map(|s| ProtocolVersion::from_str_code(s)).unwrap_or(default_version);
            self.add_account(user.to_string(), pass, char_name, srv_id, ver, 0, String::new());
            count += 1;
        }
        count
    }

    pub fn start_account(shared: &Arc<Mutex<HostRuntime>>, account_id: u32) {
        let (gen, delay_secs) = {
            let Ok(mut h) = shared.lock() else { return };
            if !h.accounts.iter().any(|a| a.id == account_id) { return; }
            let was_running = h.worlds.get(&account_id).map(|w| {
                matches!(w.phase, SessionPhase::Connecting | SessionPhase::Auth | SessionPhase::CharSelect | SessionPhase::InGame)
            }).unwrap_or(false);
            let g = h.next_gen;
            h.next_gen += 1;
            h.session_gens.insert(account_id, g);
            h.action_queues.remove(&account_id);
            // Automatically hook the newly started account into the Official Pure-Rust iOS Game Viewer!
            if h.viewed_account_id.is_none() || h.viewed_account_id == Some(PREVIEW_ACCOUNT_ID) {
                h.viewed_account_id = Some(account_id);
            }
            if h.viewed_account_id == Some(account_id) {
                h.ios_ui.screen_mode = crate::ios_renderer::IosScreenMode::Auto;
            }
            if let Some(w) = h.worlds.get_mut(&account_id) {
                w.phase = SessionPhase::Connecting;
                w.status_text = "Đang kết nối máy chủ...".into();
            }
            (g, if was_running { 2 } else { 0 })
        };
        if delay_secs > 0 {
            spawn_session_thread_with_delay(Arc::clone(shared), account_id, gen, delay_secs);
        } else {
            spawn_session_thread(Arc::clone(shared), account_id, gen);
        }
    }

    /// Clean NSOVTIDOL ReLogin: tears down existing TCP socket first, waits 2s for TeaMobi server FIN cleanup, then reconnects!
    pub fn relogin_account(shared: &Arc<Mutex<HostRuntime>>, account_id: u32) {
        let gen = {
            let Ok(mut h) = shared.lock() else { return };
            if !h.accounts.iter().any(|a| a.id == account_id) { return; }
            let g = h.next_gen;
            h.next_gen += 1;
            h.session_gens.insert(account_id, g);
            h.action_queues.remove(&account_id);
            if let Some(w) = h.worlds.get_mut(&account_id) {
                w.reset_to_offline("Đang ReLogin (chờ 2s)...".into(), SessionPhase::Connecting);
            }
            h.push_global_log(format!("[RELOGIN] Đang ReLogin sạch tài khoản #{}...", account_id));
            g
        };
        spawn_session_thread_with_delay(Arc::clone(shared), account_id, gen, 2);
    }

    pub fn stop_account(&mut self, account_id: u32) {
        let g = self.next_gen;
        self.next_gen += 1;
        self.session_gens.insert(account_id, g);
        self.queue_action(account_id, OutgoingAction::Disconnect);
        if let Some(w) = self.worlds.get_mut(&account_id) {
            w.reset_to_offline("Đã dừng".into(), SessionPhase::Offline);
        }
    }

    // ======================= SELECTION & BULK OPS =======================

    pub fn set_select(&mut self, id: u32, selected: bool) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) { a.selected = selected; }
    }

    pub fn select_all(&mut self, selected: bool) {
        for a in &mut self.accounts { a.selected = selected; }
    }

    pub fn toggle_auto(&mut self, id: u32) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.auto_enabled = !a.auto_enabled;
            let state = a.auto_enabled;
            self.persistence.save_accounts(&self.accounts);
            if let Some(w) = self.worlds.get_mut(&id) {
                w.push_log(format!("[AUTO] {}", if state { "BẬT" } else { "TẮT" }));
            }
        }
    }

    pub fn set_auto_selected(&mut self, turn_on: bool) -> u32 {
        let mut n = 0;
        for a in &mut self.accounts {
            if a.selected { a.auto_enabled = turn_on; n += 1; }
        }
        self.persistence.save_accounts(&self.accounts);
        n
    }

    pub fn set_group_selected(&mut self, group_name: String) -> u32 {
        let mut n = 0;
        for a in &mut self.accounts {
            if a.selected { a.group_name = group_name.clone(); n += 1; }
        }
        self.persistence.save_accounts(&self.accounts);
        n
    }

    pub fn save_global_config(&mut self, cfg: GameplayConfig, apply_to_selected: bool) -> u32 {
        self.global_config = cfg.clone();
        self.persistence.save_global_config(&self.global_config);
        let mut applied = 0u32;
        if apply_to_selected {
            for a in &mut self.accounts {
                if a.selected { a.config = cfg.clone(); applied += 1; }
            }
            self.persistence.save_accounts(&self.accounts);
            self.push_global_log(format!("[CẤU HÌNH] Đã lưu & áp cho {} TK đã chọn", applied));
        }
        applied
    }

    pub fn save_account_config(&mut self, id: u32, cfg: GameplayConfig) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.config = cfg;
            self.persistence.save_accounts(&self.accounts);
        }
    }

    // ======================= SERVER & PROXY CRUD =======================

    pub fn add_server(&mut self, name: String, host: String, port: u16, server_type: u8) -> u32 {
        let id = self.next_server_id;
        self.next_server_id += 1;
        self.servers.push(ServerEntry { id, name, host, port, server_type, builtin: false });
        self.persistence.save_servers(&self.servers);
        id
    }

    pub fn delete_server(&mut self, id: u32) {
        self.servers.retain(|s| s.id != id || s.builtin);
        self.persistence.save_servers(&self.servers);
    }

    pub fn add_proxy(&mut self, name: String, kind: ProxyKind, host: String, port: u16, user: String, pass: String) -> u32 {
        let id = self.next_proxy_id;
        self.next_proxy_id += 1;
        self.proxies.push(ProxyEntry {
            id, name, kind, host, port, user, pass, last_ping_ms: -1, last_status: "Chưa test".into(),
        });
        self.persistence.save_proxies(&self.proxies);
        id
    }

    pub fn delete_proxy(&mut self, id: u32) {
        self.proxies.retain(|p| p.id != id);
        for a in &mut self.accounts { if a.proxy_id == id { a.proxy_id = 0; } }
        self.persistence.save_proxies(&self.proxies);
        self.persistence.save_accounts(&self.accounts);
    }

    pub fn test_proxy(&mut self, id: u32) -> String {
        let Some(p) = self.proxies.iter().find(|x| x.id == id).cloned() else { return "Không tìm thấy Proxy".into(); };
        let (th, tp) = self.servers.first().map(|s| (s.host.clone(), s.port)).unwrap_or(("27.0.12.108".into(), 14445));
        match test_proxy_connection(&p, &th, tp) {
            Ok(ms) => {
                if let Some(pe) = self.proxies.iter_mut().find(|x| x.id == id) {
                    pe.last_ping_ms = ms;
                    pe.last_status = format!("OK ({}ms)", ms);
                }
                format!("OK ({}ms)", ms)
            }
            Err(err) => {
                if let Some(pe) = self.proxies.iter_mut().find(|x| x.id == id) {
                    pe.last_ping_ms = -1;
                    pe.last_status = err.clone();
                }
                err
            }
        }
    }

    // ======================= VIEWER INTERACTIVE ENGINE =======================

    fn viewed_world(&self, aid: u32) -> Option<&LiveWorld> {
        if aid == PREVIEW_ACCOUNT_ID {
            Some(&self.preview_world)
        } else {
            self.worlds.get(&aid)
        }
    }

    fn viewed_world_mut(&mut self, aid: u32) -> Option<&mut LiveWorld> {
        if aid == PREVIEW_ACCOUNT_ID {
            Some(&mut self.preview_world)
        } else {
            self.worlds.get_mut(&aid)
        }
    }

    pub fn bind_viewer(&mut self, account_id: Option<u32>) {
        self.viewed_account_id = account_id;
        self.ios_ui.cam_initialized = false;
        self.ios_ui.show_bag = false;
        self.ios_ui.show_game_menu = false;
        if let Some(id) = account_id {
            if id != PREVIEW_ACCOUNT_ID {
                self.ios_ui.screen_mode = crate::ios_renderer::IosScreenMode::Auto;
            }
        }
    }

    /// Exact verified `(tile_id, bg_id)` metadata matching `NSOVTIDOL-v1.0.18.jar` renders.
    fn verified_map_meta(map_id: u16, fallback_tile_id: u8) -> (u8, u8) {
        match map_id {
            1 | 2 | 3 | 4 | 5 | 6 | 10 | 11 | 12 | 17 | 32 | 43 | 48 => (1, 0),
            22..=26 => (2, 3),  // Làng Tone & sea maps
            27..=31 => (2, 0),  // Làng Haruna & waterfalls
            38..=40 => (2, 9),  // Rừng Đào sunset
            56..=59 => (1, 9),  // Đền Orochi & Sân sau đền Orochi
            60..=70 => (3, 6),  // Snow mountains
            72..=75 => (2, 7),  // Thác Sương
            91..=134 => (4, 5), // Caves
            _ => (fallback_tile_id.clamp(1, 5), (map_id % 8) as u8),
        }
    }

    /// Enter or switch any of the 161 real maps in Offline Terrain Explorer mode (real physics + real assets!).
    pub fn enter_map_preview(&mut self, map_id: u16, tile_id_override: u8, bg_id_override: u8) {
        let aid = match self.viewed_account_id {
            Some(v) => v,
            None => {
                self.viewed_account_id = Some(PREVIEW_ACCOUNT_ID);
                PREVIEW_ACCOUNT_ID
            }
        };
        let map = self.maps.get_or_default(map_id);
        let (def_tile, def_bg) = Self::verified_map_meta(map_id, map.tile_id);
        let tile_id = if tile_id_override >= 1 && tile_id_override <= 5 { tile_id_override } else { def_tile };
        let bg_id = if bg_id_override <= 16 { bg_id_override } else { def_bg };
        let spawn_x = (map.width as i32 * 24 / 3).clamp(96, (map.width as i32 * 24 - 96).max(96));
        let spawn_y = map.find_street_spawn_y(spawn_x);
        let map_name = self.gamedata.map_name(map_id).unwrap_or(&map.name).to_string();

        if let Some(w) = self.viewed_world_mut(aid) {
            w.is_map_preview = true;
            w.map_id = map_id;
            w.tile_id = tile_id;
            w.bg_id = bg_id;
            w.map_name = map_name;
            w.body.x = spawn_x;
            w.body.y = spawn_y;
            w.body.vx = 0;
            w.body.vy = 0;
            w.body.on_ground = true;
            w.walk_target = None;
            w.hold_dir = 0;
            w.hp = w.max_hp.max(100);
            w.mp = w.max_mp.max(100);
            w.active_cast = None;
            w.projectiles.clear();
            w.effects.clear();
            w.float_texts.clear();
            w.mob_hit_ticks.clear();

            // Place 3 practice training dummies on real map terrain ONLY in Offline Map Preview so user can test skills, projectiles & hit FX immediately!
            let max_px = (map.width as i32 * 24 - 96).max(96);
            let mut preview_mobs = Vec::with_capacity(3);
            for (idx, offset) in [110i32, 220, -130].iter().enumerate() {
                let mx = (spawn_x + offset).clamp(72, max_px);
                let my = map.find_street_spawn_y(mx);
                preview_mobs.push(crate::protocol::ParsedMob {
                    id: idx as u8,
                    template_id: (idx as i16 % 2) + 1,
                    hp: 12000,
                    max_hp: 12000,
                    level: 95 + idx as u8 * 2,
                    x: mx,
                    y: my,
                    status: 5,
                    level_boss: if idx == 1 { 1 } else { 0 },
                    is_boss: false,
                });
            }
            w.mobs = preview_mobs;
            w.target_mob_id = Some(0);
        }
    }

    /// Smoothly steps physics & combat visuals for offline map preview (30Hz!).
    pub fn step_viewer_preview_tick(&mut self) {
        let Some(aid) = self.viewed_account_id else { return };
        let is_prev = self.viewed_world(aid).map(|w| w.is_map_preview && w.phase != SessionPhase::InGame).unwrap_or(false);
        if !is_prev { return; }
        let map_id = self.viewed_world(aid).map(|w| w.map_id).unwrap_or(10);
        let map = self.maps.get_or_default(map_id);
        let host_ptr = self as *mut HostRuntime;
        // Safety: disjoint field borrows (`gamedata` immutable, `worlds`/`preview_world` mutable)
        unsafe {
            let db = &(*host_ptr).gamedata;
            if let Some(w) = (*host_ptr).viewed_world_mut(aid) {
                w.decay_visuals();
                w.step_combat_visuals(db);
                let _ = w.step_local_physics(&map);
            }
        }
    }

    /// Continuous Analog / D-Pad input state from GameViewScreen (supports Run, Double-Jump, Drop-Down!).
    pub fn viewer_set_input(&mut self, dir: i8, jump: bool, down: bool) {
        let Some(aid) = self.viewed_account_id else { return };
        if let Some(w) = self.viewed_world_mut(aid) {
            w.hold_dir = dir.clamp(-1, 1);
            if jump { w.hold_jump = true; }
            if down { w.hold_down = true; }
        }
    }

    /// Tap anywhere on world canvas: smoothly walks along real terrain to ground, Mob, NPC, Waypoint, or Item!
    pub fn viewer_tap_world(&mut self, wx: i32, wy: i32) {
        let Some(aid) = self.viewed_account_id else { return };
        let map_id = match self.viewed_world(aid) {
            Some(w) if w.phase == SessionPhase::InGame || w.is_map_preview => w.map_id,
            _ => return,
        };
        let map = self.maps.get_or_default(map_id);
        let max_x = (map.width as i32 * 24 - 24).max(24);
        let mut queued_act: Option<OutgoingAction> = None;

        if let Some(w) = self.viewed_world_mut(aid) {
            w.hold_dir = 0;
            // 1. Tapped Mob -> lock target & walk into range to attack!
            if let Some(mob) = w.mobs.iter().find(|m| m.hp > 0 && (m.x - wx).abs() <= 38 && (m.y - 20 - wy).abs() <= 44) {
                let (mid, mx, my) = (mob.id, mob.x, mob.y);
                w.target_mob_id = Some(mid);
                if (mx - w.body.x).abs() <= 80 && (my - w.body.y).abs() <= 64 {
                    w.walk_target = None;
                    w.attack_anim_ticks = 6;
                    if !w.is_map_preview {
                        queued_act = Some(OutgoingAction::AttackMobs(vec![mid]));
                    }
                } else {
                    w.walk_target = Some((mx, my));
                    w.pending_interact = PendingInteract::AttackMob(mid);
                }
            } else if let Some(npc) = w.npcs.iter().find(|n| (n.x - wx).abs() <= 34 && (n.y - 24 - wy).abs() <= 46) {
                // 2. Tapped NPC -> walk to NPC and open dialog!
                let (tid, nx, ny) = (npc.template_id as i16, npc.x, npc.y);
                if (nx - w.body.x).abs() <= 54 && (ny - w.body.y).abs() <= 54 {
                    w.walk_target = None;
                    if !w.is_map_preview {
                        queued_act = Some(OutgoingAction::OpenNpc(tid));
                    }
                } else {
                    w.walk_target = Some((nx, ny));
                    w.pending_interact = PendingInteract::TalkNpc(tid);
                }
            } else if let Some(it) = w.items.iter().find(|i| (i.x - wx).abs() <= 30 && (i.y - wy).abs() <= 30) {
                // 3. Tapped Dropped Item -> walk to item and pick up!
                let (iid, ix, iy) = (it.id, it.x, it.y);
                if (ix - w.body.x).abs() <= 54 && (iy - w.body.y).abs() <= 54 {
                    w.walk_target = None;
                    if !w.is_map_preview {
                        queued_act = Some(OutgoingAction::PickItem(iid));
                    }
                } else {
                    w.walk_target = Some((ix, iy));
                    w.pending_interact = PendingInteract::PickItem(iid);
                }
            } else if let Some(wp) = w.waypoints.iter().find(|p| wx >= (p.min_x as i32 - 20) && wx <= (p.max_x as i32 + 20) && wy >= (p.min_y as i32 - 30) && wy <= (p.max_y as i32 + 20)) {
                // 4. Tapped Waypoint -> walk to portal & cross map!
                let cx = (wp.min_x as i32 + wp.max_x as i32) / 2;
                let cy = wp.max_y as i32;
                w.walk_target = Some((cx, cy));
                w.pending_interact = PendingInteract::EnterWaypoint;
            } else {
                // 5. Walk smoothly along real Class_cs terrain to tapped point!
                w.walk_target = Some((wx.clamp(24, max_x), wy));
                w.pending_interact = PendingInteract::None;
            }
        }
        if let Some(act) = queued_act {
            self.queue_action(aid, act);
        }
    }

    pub fn viewer_control(&mut self, action: &str, arg: i32) {
        let Some(aid) = self.viewed_account_id else { return };
        match action {
            "skill" => {
                let mut out_skill = None;
                let mut target_mob = None;
                let host_ptr = self as *mut HostRuntime;
                unsafe {
                    let db = &(*host_ptr).gamedata;
                    if let Some(w) = (*host_ptr).viewed_world_mut(aid) {
                        let skill_id: i16;
                        if !w.skills.is_empty() {
                            let idx = (arg.max(0) as usize) % w.skills.len();
                            w.selected_skill_idx = idx;
                            skill_id = w.skills[idx];
                            out_skill = Some(skill_id);
                        } else {
                            w.selected_skill_idx = (arg.max(0) as usize) % 5;
                            skill_id = -(w.selected_skill_idx as i16) - 1;
                        }
                        let chosen_mob = w.target_mob_id
                            .and_then(|tid| w.mobs.iter().find(|m| m.id == tid && m.hp > 0))
                            .or_else(|| {
                                let (px, py) = (w.body.x, w.body.y);
                                w.mobs.iter().filter(|m| m.hp > 0)
                                    .min_by_key(|m| (m.x - px).abs() + (m.y - py).abs())
                            });
                        let (mid_opt, tpos) = if let Some(m) = chosen_mob {
                            (Some(m.id), (m.x, m.y))
                        } else {
                            (None, (w.body.x + (w.body.dir as i32) * 120, w.body.y))
                        };
                        if !w.is_map_preview {
                            target_mob = mid_opt;
                        }
                        w.trigger_skill_cast(db, skill_id, (w.selected_skill_idx % 5) as u8, mid_opt, tpos);
                    }
                }
                if aid != PREVIEW_ACCOUNT_ID {
                    if let Some(sid) = out_skill { self.queue_action(aid, OutgoingAction::SelectSkill(sid)); }
                    if let Some(mid) = target_mob { self.queue_action(aid, OutgoingAction::AttackMobs(vec![mid])); }
                }
            }
            "focus" => {
                if let Some(w) = self.viewed_world_mut(aid) {
                    let alive: Vec<u8> = w.mobs.iter().filter(|m| m.hp > 0).map(|m| m.id).collect();
                    if !alive.is_empty() {
                        let pos = w.target_mob_id.and_then(|t| alive.iter().position(|&id| id == t)).map(|i| (i + 1) % alive.len()).unwrap_or(0);
                        w.target_mob_id = Some(alive[pos]);
                    }
                }
            }
            "waypoint" => if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::EnterWaypoint); },
            "zones" => if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::RequestZones); },
            "change_zone" => if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::ChangeZone(arg.clamp(0, 29) as u8)); },
            "use_item" => if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::UseBagItem(arg.clamp(0, 255) as u8)); },
            "use_hp_pot" => {
                let idx_opt = self.viewed_world(aid).and_then(|w| {
                    w.bag.iter().find(|b| {
                        self.gamedata.item_info(b.template_id).map(|t| t.item_type == 16).unwrap_or(b.template_id >= 13 && b.template_id <= 17)
                    }).map(|b| b.index)
                });
                if let Some(idx) = idx_opt {
                    if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::UseBagItem(idx)); }
                }
            }
            "use_mp_pot" => {
                let idx_opt = self.viewed_world(aid).and_then(|w| {
                    w.bag.iter().find(|b| {
                        self.gamedata.item_info(b.template_id).map(|t| t.item_type == 17).unwrap_or(b.template_id >= 18 && b.template_id <= 22)
                    }).map(|b| b.index)
                });
                if let Some(idx) = idx_opt {
                    if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::UseBagItem(idx)); }
                }
            }
            "revive_town" => if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::Revive(true)); },
            "revive_here" => if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::Revive(false)); },
            "close_dialog" => { if let Some(w) = self.viewed_world_mut(aid) { w.npc_dialog = None; } }
            "npc_choice" => {
                let nid = self.viewed_world(aid).and_then(|w| w.npc_dialog.as_ref()).map(|d| d.npc_id).unwrap_or(0);
                if let Some(w) = self.viewed_world_mut(aid) { w.npc_dialog = None; }
                if aid != PREVIEW_ACCOUNT_ID { self.queue_action(aid, OutgoingAction::NpcMenuChoice(nid, arg.clamp(0, 20) as u8, 0)); }
            }
            "exit_preview" => {
                if let Some(w) = self.viewed_world_mut(aid) { w.is_map_preview = false; }
            }
            "toggle_flag" => {
                if arg >= 0 && arg < 32 {
                    let mask = 1u32 << (arg as u32);
                    if let Some(a) = self.accounts.iter_mut().find(|x| x.id == aid) {
                        a.config.flags ^= mask;
                        self.persistence.save_accounts(&self.accounts);
                    }
                }
            }
            "toggle_gdl" => self.gdl_mode = !self.gdl_mode,
            _ => {}
        }
    }

    // ======================= JSON SNAPSHOTS FOR iOS =======================

    pub fn host_state_json(&self) -> String {
        let mut o = String::with_capacity(8192);
        let online = self.accounts.iter().filter(|a| {
            self.worlds.get(&a.id).map(|w| matches!(w.phase, SessionPhase::InGame | SessionPhase::CharSelect | SessionPhase::Auth | SessionPhase::Connecting)).unwrap_or(false)
        }).count();
        let selected = self.accounts.iter().filter(|a| a.selected).count();

        o.push('{');
        o.push_str(&format!("\"online_count\":{},\"selected_count\":{},\"gdl\":{},\"map_count\":{},", online, selected, self.gdl_mode, self.maps.len()));
        match self.viewed_account_id {
            Some(v) => o.push_str(&format!("\"viewed_id\":{},", v)),
            None => o.push_str("\"viewed_id\":null,"),
        }

        let gc = &self.global_config;
        o.push_str(&format!(
            "\"global_config\":{{\"hp_min\":{},\"mp_min\":{},\"map_id\":{},\"zone_id\":{},\"range\":{},\"skill_slot\":{},\"flags\":{}}},",
            gc.hp_min, gc.mp_min, gc.map_id, gc.zone_id, gc.attack_range, gc.skill_slot, gc.flags
        ));

        o.push_str("\"accounts\":[");
        for (i, a) in self.accounts.iter().enumerate() {
            if i > 0 { o.push(','); }
            let w = self.worlds.get(&a.id);
            let srv_name = self.servers.iter().find(|s| s.id == a.server_id).map(|s| s.name.as_str()).unwrap_or("—");
            let proxy_name = self.proxies.iter().find(|p| p.id == a.proxy_id).map(|p| p.name.as_str()).unwrap_or("Trực tiếp");
            let phase = w.map(|x| x.phase.as_str()).unwrap_or("OFFLINE");
            let status = w.map(|x| x.status_text.as_str()).unwrap_or("Chưa kết nối");
            let cname = w.map(|x| if x.char_name.is_empty() { a.char_name.as_str() } else { x.char_name.as_str() }).unwrap_or(&a.char_name);
            let lv = w.map(|x| x.level).unwrap_or(0);
            let hp = w.map(|x| x.hp).unwrap_or(0);
            let max_hp = w.map(|x| x.max_hp).unwrap_or(100);
            let mp = w.map(|x| x.mp).unwrap_or(0);
            let max_mp = w.map(|x| x.max_mp).unwrap_or(100);
            let yen = w.map(|x| x.yen).unwrap_or(0);
            let xu = w.map(|x| x.xu).unwrap_or(0);
            let luong = w.map(|x| x.luong).unwrap_or(0);
            let map_id = w.map(|x| x.map_id).unwrap_or(a.config.map_id);
            let map_name = w.map(|x| x.map_name.as_str()).unwrap_or("—");
            let zone_id = w.map(|x| x.zone_id).unwrap_or(a.config.zone_id);
            let rx = w.map(|x| x.packets_rx).unwrap_or(0);
            let ping = w.map(|x| x.ping_ms).unwrap_or(-1);

            o.push_str(&format!(
                "{{\"id\":{},\"selected\":{},\"user\":\"{}\",\"char\":\"{}\",\"server_id\":{},\"server_name\":\"{}\",\"ver_idx\":{},\"ver\":\"{}\",\"proxy_id\":{},\"proxy_name\":\"{}\",\"group\":\"{}\",\"auto\":{},\"phase\":\"{}\",\"status\":\"{}\",\"lv\":{},\"hp\":{},\"max_hp\":{},\"mp\":{},\"max_mp\":{},\"yen\":{},\"xu\":{},\"luong\":{},\"map_id\":{},\"map_name\":\"{}\",\"zone\":{},\"rx\":{},\"ping\":{},\"cfg\":{{\"hp_min\":{},\"mp_min\":{},\"map_id\":{},\"zone_id\":{},\"range\":{},\"skill_slot\":{},\"flags\":{}}}}}",
                a.id, a.selected, json_escape(&a.user), json_escape(cname),
                a.server_id, json_escape(srv_name), a.version.to_index(), a.version.short_code(),
                a.proxy_id, json_escape(proxy_name), json_escape(&a.group_name),
                a.auto_enabled, phase, json_escape(status),
                lv, hp, max_hp, mp, max_mp, yen, xu, luong,
                map_id, json_escape(map_name), zone_id, rx, ping,
                a.config.hp_min, a.config.mp_min, a.config.map_id, a.config.zone_id,
                a.config.attack_range, a.config.skill_slot, a.config.flags
            ));
        }

        o.push_str("],\"servers\":[");
        for (i, s) in self.servers.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"host\":\"{}\",\"port\":{},\"server_type\":{},\"builtin\":{}}}",
                s.id, json_escape(&s.name), json_escape(&s.host), s.port, s.server_type, s.builtin
            ));
        }

        o.push_str("],\"proxies\":[");
        for (i, p) in self.proxies.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"kind\":{},\"kind_str\":\"{}\",\"host\":\"{}\",\"port\":{},\"user\":\"{}\",\"ping\":{},\"status\":\"{}\"}}",
                p.id, json_escape(&p.name), p.kind as u8, p.kind.as_str(),
                json_escape(&p.host), p.port, json_escape(&p.user), p.last_ping_ms, json_escape(&p.last_status)
            ));
        }

        o.push_str("],\"logs\":[");
        let start = self.global_logs.len().saturating_sub(40);
        for (i, l) in self.global_logs.iter().skip(start).enumerate() {
            if i > 0 { o.push(','); }
            o.push('"'); o.push_str(&json_escape(l)); o.push('"');
        }
        o.push_str("]}");
        o
    }

    /// Emits rich live SceneDto with REAL GameData names, PartInfo rects, and smooth animation state!
    pub fn viewer_scene_json(&self) -> String {
        let Some(aid) = self.viewed_account_id else { return "null".into(); };
        let Some(w) = self.viewed_world(aid) else { return "null".into(); };
        let acc_opt = if aid == PREVIEW_ACCOUNT_ID {
            None
        } else {
            self.accounts.iter().find(|a| a.id == aid)
        };
        if aid != PREVIEW_ACCOUNT_ID && acc_opt.is_none() {
            return "null".into();
        }
        let db = &self.gamedata;

        let mut o = String::with_capacity(12288);
        let cache_dir = self.persistence.root.join("cache").join("img");
        let mob_cache_dir = self.persistence.root.join("cache").join("mob");
        let (acc_id, acc_user, srv_name, acc_ver, acc_auto, acc_flags) = match acc_opt {
            Some(acc) => (
                acc.id,
                acc.user.as_str(),
                self.servers.iter().find(|s| s.id == acc.server_id).map(|s| s.name.as_str()).unwrap_or("NSO"),
                acc.version.short_code(),
                acc.auto_enabled,
                acc.config.flags,
            ),
            None => (
                PREVIEW_ACCOUNT_ID,
                "Offline Map",
                "161 Map Gốc",
                "2.5.1",
                false,
                self.global_config.flags,
            ),
        };
        o.push('{');
        o.push_str(&format!(
            "\"account_id\":{},\"user\":\"{}\",\"server_name\":\"{}\",\"ver\":\"{}\",\"auto\":{},\"cfg_flags\":{},\"gdl\":{},\"preview\":{},\"phase\":\"{}\",\"status\":\"{}\",\"ping\":{},\"rx\":{},\"tx\":{},\"img_cache\":\"{}\",\"mob_cache\":\"{}\",",
            acc_id, json_escape(acc_user), json_escape(srv_name), acc_ver,
            acc_auto, acc_flags, self.gdl_mode, w.is_map_preview,
            w.phase.as_str(), json_escape(&w.status_text), w.ping_ms, w.packets_rx, w.packets_tx,
            json_escape(&cache_dir.to_string_lossy()),
            json_escape(&mob_cache_dir.to_string_lossy())
        ));
        o.push_str(&format!(
            "\"map_id\":{},\"map_name\":\"{}\",\"tile_id\":{},\"bg_id\":{},\"zone_id\":{},\"target_mob_id\":{},",
            w.map_id, json_escape(&w.map_name), w.tile_id, w.bg_id, w.zone_id,
            w.target_mob_id.map(|v| v as i32).unwrap_or(-1)
        ));

        // MyChar + exact 30-frame `Class_ev.ed[0..29]` PartInfo frames!
        let cf_idx = if let Some(cast) = &w.active_cast {
            cast.cur_char_frame as usize
        } else {
            match w.anim_state {
                1 => 2 + ((w.move_sync_div as usize / 2) % 5), // 5-frame Run cycle (ed[2..6])
                2 => 7,                                        // Jump up (ed[7])
                6 => 8 + ((w.move_sync_div as usize / 2) % 4), // 4-frame Ninja Khinh Công somersault (ed[8..11])!
                3 => 12,                                       // Fall (ed[12])
                4 => 13,                                       // Ground Attack (ed[13])
                5 => 21,                                       // Dead / Injured (ed[21])
                _ => (w.move_sync_div as usize / 12) % 2,      // Stand breath (ed[0..1])
            }
        };
        let hp_pots: i32 = w.bag.iter().filter(|b| {
            db.item_info(b.template_id).map(|t| t.item_type == 16).unwrap_or(b.template_id >= 13 && b.template_id <= 17)
        }).map(|b| b.quantity).sum();
        let mp_pots: i32 = w.bag.iter().filter(|b| {
            db.item_info(b.template_id).map(|t| t.item_type == 17).unwrap_or(b.template_id >= 18 && b.template_id <= 22)
        }).map(|b| b.quantity).sum();

        o.push_str(&format!(
            "\"me\":{{\"char_id\":{},\"name\":\"{}\",\"lv\":{},\"hp\":{},\"max_hp\":{},\"mp\":{},\"max_mp\":{},\"exp\":{},\"yen\":{},\"xu\":{},\"luong\":{},\"x\":{},\"y\":{},\"vx\":{},\"vy\":{},\"dir\":{},\"head\":{},\"anim\":{},\"on_ground\":{},\"jump_cnt\":{},\"in_water\":{},\"hp_pots\":{},\"mp_pots\":{},\"sel_skill\":{},\"kills\":{},\"parts\":",
            w.char_id, json_escape(&w.char_name), w.level, w.hp, w.max_hp, w.mp, w.max_mp,
            w.exp, w.yen, w.xu, w.luong, w.body.x, w.body.y, w.body.vx, w.body.vy,
            w.body.dir, w.head, w.anim_state, w.body.on_ground, w.body.jump_count,
            w.body.in_water, hp_pots, mp_pots, w.selected_skill_idx, w.kills
        ));
        push_part_set_json(&mut o, db, w.head, w.body_part, w.leg_part, w.weapon_part, cf_idx);
        o.push_str("},");

        // Char slots (with real PartInfo for authentic Class_ei Character Select!)
        o.push_str("\"char_slots\":[");
        for (i, c) in w.char_slots.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"name\":\"{}\",\"sect\":\"{}\",\"lv\":{},\"gender\":{},\"head\":{},\"parts\":",
                json_escape(&c.name), json_escape(&c.sect), c.level, c.gender, c.head
            ));
            push_part_set_json(&mut o, db, c.head, c.body, c.leg, c.weapon, 0);
            o.push('}');
        }

        // Waypoints
        o.push_str("],\"waypoints\":[");
        for (i, wp) in w.waypoints.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"min_x\":{},\"min_y\":{},\"max_x\":{},\"max_y\":{}}}", wp.min_x, wp.min_y, wp.max_x, wp.max_y));
        }

        // Mobs with REAL Vietnamese names from vMap + exact Class_ci atlas sub-rects when present!
        o.push_str("],\"mobs\":[");
        let anim_tick = (w.move_sync_div as usize) / 3;
        for (i, m) in w.mobs.iter().enumerate() {
            if i > 0 { o.push(','); }
            let mname = db.mob_name(m.template_id);
            let is_hit = w.mob_hit_ticks.get(&m.id).copied().unwrap_or(0) > 0;
            o.push_str(&format!(
                "{{\"id\":{},\"tid\":{},\"name\":\"{}\",\"hp\":{},\"max_hp\":{},\"lv\":{},\"x\":{},\"y\":{},\"status\":{},\"lvl_boss\":{},\"is_boss\":{},\"hit\":{},\"f\":",
                m.id, m.template_id, json_escape(&mname), m.hp, m.max_hp, m.level, m.x, m.y, m.status, m.level_boss, m.is_boss, is_hit
            ));
            if let Some(def) = db.mob_sprites.get(&m.template_id) {
                if !def.frames.is_empty() {
                    let fidx = (anim_tick + m.id as usize) % def.frames.len();
                    o.push('[');
                    for (si, sr) in def.frames[fidx].iter().enumerate() {
                        if si > 0 { o.push(','); }
                        o.push_str(&format!(
                            "{{\"x\":{},\"y\":{},\"w\":{},\"h\":{},\"dx\":{},\"dy\":{}}}",
                            sr.x, sr.y, sr.w, sr.h, sr.dx, sr.dy
                        ));
                    }
                    o.push(']');
                } else {
                    o.push_str("null");
                }
            } else {
                o.push_str("null");
            }
            o.push('}');
        }

        // NPCs with REAL Vietnamese names & real PartInfo from vMap!
        o.push_str("],\"npcs\":[");
        for (i, n) in w.npcs.iter().enumerate() {
            if i > 0 { o.push(','); }
            let nname = db.npc_name(n.template_id);
            o.push_str(&format!("{{\"id\":{},\"tid\":{},\"name\":\"{}\",\"x\":{},\"y\":{},\"parts\":", n.id, n.template_id, json_escape(&nname), n.x, n.y));
            if let Some((h, b, l)) = db.npc_parts(n.template_id) {
                push_part_set_json(&mut o, db, h, b, l, -1, 0);
            } else {
                o.push_str("null");
            }
            o.push('}');
        }

        // Dropped Items with REAL Vietnamese names & icon rects from vItem!
        o.push_str("],\"items\":[");
        for (i, it) in w.items.iter().enumerate() {
            if i > 0 { o.push(','); }
            let iname = db.item_name(it.template_id);
            let icon_id = db.item_info(it.template_id).map(|t| t.icon_id).unwrap_or(-1);
            o.push_str(&format!("{{\"id\":{},\"tid\":{},\"name\":\"{}\",\"x\":{},\"y\":{},\"icon\":", it.id, it.template_id, json_escape(&iname), it.x, it.y));
            push_small_rect_json(&mut o, db.resolve_small_img(icon_id), icon_id, 0, 0);
            o.push('}');
        }

        // Other Players with real PartInfo
        o.push_str("],\"players\":[");
        for (i, p) in w.other_players.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"lv\":{},\"x\":{},\"y\":{},\"dir\":{},\"head\":{},\"parts\":",
                p.char_id, json_escape(&p.name), p.level, p.x, p.y, p.dir, p.head
            ));
            push_part_set_json(&mut o, db, p.head, p.body, p.leg, p.weapon, 0);
            o.push('}');
        }

        // Effects (with real resolved `nj_effect` SmallImage frame rects!) & Flying Projectiles (`nj_arrow`) & Floats
        o.push_str("],\"effects\":[");
        for (i, fx) in w.effects.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"kind\":{},\"x\":{},\"y\":{},\"dir\":{},\"age\":{},\"life\":{},\"img\":",
                fx.kind, fx.x, fx.y, fx.dir, fx.age, fx.life
            ));
            if let Some(ep) = db.effect_paint(fx.eff_id) {
                if !ep.frames.is_empty() {
                    let fidx = ((fx.age as usize) / 2).min(ep.frames.len() - 1);
                    let fr = ep.frames[fidx];
                    push_small_rect_json(&mut o, db.resolve_small_img(fr.img_id), fr.img_id, fr.dx as i16, fr.dy as i16);
                } else {
                    o.push_str("null");
                }
            } else {
                o.push_str("null");
            }
            o.push('}');
        }
        o.push_str("],\"projectiles\":[");
        for (i, pr) in w.projectiles.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"x\":{},\"y\":{},\"tx\":{},\"ty\":{},\"dir\":{},\"kind\":{},\"age\":{},\"img\":",
                pr.x as i32, pr.y as i32, pr.tx, pr.ty, pr.dir, pr.fallback_kind, pr.age
            ));
            if let Some(ap) = db.arrow_paint(pr.arrow_id) {
                let img_id = ap.img_ids[(pr.age as usize) % 3];
                if img_id >= 0 {
                    push_small_rect_json(&mut o, db.resolve_small_img(img_id), img_id, 0, 0);
                } else {
                    o.push_str("null");
                }
            } else {
                o.push_str("null");
            }
            o.push('}');
        }
        o.push_str("],\"floats\":[");
        for (i, ft) in w.float_texts.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"x\":{},\"y\":{},\"text\":\"{}\",\"heal\":{},\"life\":{}}}", ft.x, ft.y, json_escape(&ft.text), ft.is_heal, ft.life));
        }

        // Real Skills with names, icon rects from vSkill, AND live cooldown ms!
        let now_ms = crate::world::now_epoch_ms();
        o.push_str("],\"skills\":[");
        for (i, &sid) in w.skills.iter().enumerate() {
            if i > 0 { o.push(','); }
            let info = db.skill_info(sid);
            let sname = info.map(|s| s.name.as_str()).unwrap_or("Chiêu");
            let icon_id = info.map(|s| s.icon_id).unwrap_or(-1);
            let cd_total = info.map(|s| s.cooldown_ms.max(250)).unwrap_or(550);
            let cd_left = w.skill_ready_at_ms.get(&sid).copied().unwrap_or(0).saturating_sub(now_ms) as i32;
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"cd_left\":{},\"cd_total\":{},\"icon\":",
                sid, json_escape(sname), cd_left, cd_total
            ));
            push_small_rect_json(&mut o, db.resolve_small_img(icon_id), icon_id, 0, 0);
            o.push('}');
        }

        // Real Bag items with Vietnamese names & icon rects from vItem!
        o.push_str("],\"bag\":[");
        for (i, b) in w.bag.iter().enumerate() {
            if i > 0 { o.push(','); }
            let iname = db.item_name(b.template_id);
            let icon_id = db.item_info(b.template_id).map(|t| t.icon_id).unwrap_or(-1);
            o.push_str(&format!("{{\"idx\":{},\"tid\":{},\"name\":\"{}\",\"qty\":{},\"lock\":{},\"icon\":", b.index, b.template_id, json_escape(&iname), b.quantity, b.is_lock));
            push_small_rect_json(&mut o, db.resolve_small_img(icon_id), icon_id, 0, 0);
            o.push('}');
        }

        // Zones, Chat, Logs, NPC Dialog
        o.push_str("],\"zones\":[");
        for (i, z) in w.zones.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"id\":{},\"players\":{},\"max\":{}}}", z.zone_id, z.players, z.max_players));
        }
        o.push_str("],\"chat\":[");
        for (i, c) in w.chat_lines.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push('"'); o.push_str(&json_escape(c)); o.push('"');
        }
        o.push_str("],\"logs\":[");
        for (i, l) in w.session_logs.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push('"'); o.push_str(&json_escape(l)); o.push('"');
        }
        o.push_str("],\"npc_dialog\":");
        if let Some(d) = &w.npc_dialog {
            o.push_str(&format!(
                "{{\"npc_id\":{},\"title\":\"{}\",\"text\":\"{}\",\"options\":[",
                d.npc_id, json_escape(&d.title), json_escape(&d.text)
            ));
            for (i, opt) in d.options.iter().enumerate() {
                if i > 0 { o.push(','); }
                o.push('"'); o.push_str(&json_escape(opt)); o.push('"');
            }
            o.push_str("]}");
        } else {
            o.push_str("null");
        }
        o.push('}');
        o
    }
}
