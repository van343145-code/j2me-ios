//! Multi-Account HostRuntime & Viewer Scene Bridge (NsoNST.Host + NsoNST.Viewer equivalent).
//! Zero fake accounts or simulated gameplay: manages real accounts, servers, proxies,
//! live TCP sessions, global config sync, groups, and on-demand Viewer snapshots (0 FPS when unbound).

use std::collections::{HashMap, VecDeque};
use std::path::Path;
use std::sync::{Arc, Mutex};

use crate::net::test_proxy_connection;
use crate::session::spawn_session_thread;
use crate::shared::{
    json_escape, AccountRecord, GameplayConfig, Persistence, ProtocolVersion, ProxyEntry,
    ProxyKind, ServerEntry,
};
use crate::terrain::MapRegistry;
use crate::world::{LiveWorld, OutgoingAction, SessionPhase};

pub struct HostRuntime {
    pub persistence: Persistence,
    pub maps: MapRegistry,
    pub accounts: Vec<AccountRecord>,
    pub servers: Vec<ServerEntry>,
    pub proxies: Vec<ProxyEntry>,
    pub global_config: GameplayConfig,
    pub worlds: HashMap<u32, LiveWorld>,
    pub action_queues: HashMap<u32, Vec<OutgoingAction>>,
    pub session_gens: HashMap<u32, u64>,
    pub viewed_account_id: Option<u32>,
    pub gdl_mode: bool,
    pub global_logs: VecDeque<String>,
    next_account_id: u32,
    next_server_id: u32,
    next_proxy_id: u32,
    next_gen: u64,
}

impl HostRuntime {
    pub fn new(assets_dir: &Path, data_dir: &Path) -> Self {
        let persistence = Persistence::new(data_dir);
        let maps = MapRegistry::load_from_dir(assets_dir);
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

        let mut rt = Self {
            persistence,
            maps,
            accounts,
            servers,
            proxies,
            global_config,
            worlds,
            action_queues: HashMap::new(),
            session_gens: HashMap::new(),
            viewed_account_id: None,
            gdl_mode: false,
            global_logs: VecDeque::with_capacity(80),
            next_account_id,
            next_server_id,
            next_proxy_id,
            next_gen: 1,
        };
        rt.push_global_log(format!(
            "[HOST] Sẵn sàng · {} TK đã lưu · {} Server · {} Proxy · {} Map thật",
            rt.accounts.len(),
            rt.servers.len(),
            rt.proxies.len(),
            rt.maps.len()
        ));
        rt
    }

    pub fn push_global_log(&mut self, msg: String) {
        if self.global_logs.len() >= 80 {
            self.global_logs.pop_front();
        }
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
        &mut self,
        user: String,
        pass: String,
        char_name: String,
        server_id: u32,
        version: ProtocolVersion,
        proxy_id: u32,
        group_name: String,
    ) -> u32 {
        let id = self.next_account_id;
        self.next_account_id += 1;
        let rec = AccountRecord {
            id,
            selected: false,
            user: user.clone(),
            pass,
            char_name: char_name.clone(),
            server_id,
            version,
            proxy_id,
            group_name,
            auto_enabled: true,
            config: self.global_config.clone(),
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
        &mut self,
        id: u32,
        user: String,
        pass: String,
        char_name: String,
        server_id: u32,
        version: ProtocolVersion,
        proxy_id: u32,
        group_name: String,
    ) {
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.user = user;
            if !pass.is_empty() {
                a.pass = pass;
            }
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
        if self.viewed_account_id == Some(id) {
            self.viewed_account_id = None;
        }
        self.persistence.save_accounts(&self.accounts);
        self.push_global_log(format!("[TK] Đã xóa #{}", id));
    }

    pub fn bulk_import_accounts(&mut self, raw: &str, default_server_id: u32, default_version: ProtocolVersion) -> u32 {
        let mut count = 0u32;
        for line in raw.lines() {
            let t = line.trim();
            if t.is_empty() || t.starts_with('#') {
                continue;
            }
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
        let gen = {
            let Ok(mut h) = shared.lock() else { return };
            if !h.accounts.iter().any(|a| a.id == account_id) {
                return;
            }
            let g = h.next_gen;
            h.next_gen += 1;
            h.session_gens.insert(account_id, g);
            h.action_queues.remove(&account_id);
            g
        };
        spawn_session_thread(Arc::clone(shared), account_id, gen);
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
        if let Some(a) = self.accounts.iter_mut().find(|x| x.id == id) {
            a.selected = selected;
        }
    }

    pub fn select_all(&mut self, selected: bool) {
        for a in &mut self.accounts {
            a.selected = selected;
        }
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
            if a.selected {
                a.auto_enabled = turn_on;
                n += 1;
            }
        }
        self.persistence.save_accounts(&self.accounts);
        n
    }

    pub fn set_group_selected(&mut self, group_name: String) -> u32 {
        let mut n = 0;
        for a in &mut self.accounts {
            if a.selected {
                a.group_name = group_name.clone();
                n += 1;
            }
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
                if a.selected {
                    a.config = cfg.clone();
                    applied += 1;
                }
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
            id, name, kind, host, port, user, pass,
            last_ping_ms: -1,
            last_status: "Chưa test".into(),
        });
        self.persistence.save_proxies(&self.proxies);
        id
    }

    pub fn delete_proxy(&mut self, id: u32) {
        self.proxies.retain(|p| p.id != id);
        for a in &mut self.accounts {
            if a.proxy_id == id { a.proxy_id = 0; }
        }
        self.persistence.save_proxies(&self.proxies);
        self.persistence.save_accounts(&self.accounts);
    }

    pub fn test_proxy(&mut self, id: u32) -> String {
        let Some(p) = self.proxies.iter().find(|x| x.id == id).cloned() else {
            return "Không tìm thấy Proxy".into();
        };
        let target = self.servers.first().cloned();
        let (th, tp) = target.map(|s| (s.host, s.port)).unwrap_or(("27.0.12.108".into(), 14445));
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

    // ======================= VIEWER INTERACTIVE INPUT =======================

    pub fn bind_viewer(&mut self, account_id: Option<u32>) {
        self.viewed_account_id = account_id;
    }

    pub fn viewer_tap_world(&mut self, wx: i32, wy: i32) {
        let Some(aid) = self.viewed_account_id else { return };
        let Some(w) = self.worlds.get_mut(&aid) else { return };
        if w.phase != SessionPhase::InGame { return; }

        // 1. Check tapped Mob (within 36px) -> focus & attack!
        if let Some(mob) = w.mobs.iter().find(|m| m.hp > 0 && (m.x - wx).abs() <= 36 && (m.y - 20 - wy).abs() <= 42) {
            let mid = mob.id;
            w.target_mob_id = Some(mid);
            self.queue_action(aid, OutgoingAction::AttackMobs(vec![mid]));
            return;
        }
        // 2. Check tapped NPC (within 32px) -> open NPC menu!
        if let Some(npc) = w.npcs.iter().find(|n| (n.x - wx).abs() <= 32 && (n.y - 24 - wy).abs() <= 44) {
            let tid = npc.template_id as i16;
            self.queue_action(aid, OutgoingAction::OpenNpc(tid));
            return;
        }
        // 3. Check tapped ItemMap (within 28px) -> pick item!
        if let Some(it) = w.items.iter().find(|i| (i.x - wx).abs() <= 28 && (i.y - wy).abs() <= 28) {
            let iid = it.id;
            self.queue_action(aid, OutgoingAction::PickItem(iid));
            return;
        }
        // 4. Otherwise walk toward tapped world coordinate using real terrain!
        let map = self.maps.get_or_default(w.map_id);
        let nx = wx.clamp(24, (map.width as i32 * 24 - 24).max(24));
        let ny = map.find_street_spawn_y(nx);
        w.body.dir = if nx >= w.body.x { 1 } else { -1 };
        w.body.x = nx;
        w.body.y = ny;
        self.queue_action(aid, OutgoingAction::MoveTo(nx as i16, ny as i16));
    }

    pub fn viewer_control(&mut self, action: &str, arg: i32) {
        let Some(aid) = self.viewed_account_id else { return };
        let map_id = self.worlds.get(&aid).map(|w| w.map_id).unwrap_or(10);
        let map = self.maps.get_or_default(map_id);

        match action {
            "left" | "right" | "jump" => {
                let mut move_pt = None;
                if let Some(w) = self.worlds.get_mut(&aid) {
                    if w.phase == SessionPhase::InGame {
                        match action {
                            "left" => { for _ in 0..3 { w.body.step(&map, -1, false); } }
                            "right" => { for _ in 0..3 { w.body.step(&map, 1, false); } }
                            _ => { w.body.step(&map, w.body.dir, true); }
                        }
                        move_pt = Some((w.body.x as i16, w.body.y as i16));
                    }
                }
                if let Some((x, y)) = move_pt {
                    self.queue_action(aid, OutgoingAction::MoveTo(x, y));
                }
            }
            "skill" => {
                let mut out_skill = None;
                let mut target_mob = None;
                if let Some(w) = self.worlds.get_mut(&aid) {
                    if !w.skills.is_empty() {
                        let idx = (arg.max(0) as usize) % w.skills.len();
                        w.selected_skill_idx = idx;
                        out_skill = Some(w.skills[idx]);
                    } else {
                        w.selected_skill_idx = (arg.max(0) as usize) % 5;
                    }
                    target_mob = w.target_mob_id.or_else(|| w.mobs.iter().find(|m| m.hp > 0).map(|m| m.id));
                }
                if let Some(sid) = out_skill {
                    self.queue_action(aid, OutgoingAction::SelectSkill(sid));
                }
                if let Some(mid) = target_mob {
                    self.queue_action(aid, OutgoingAction::AttackMobs(vec![mid]));
                }
            }
            "focus" => {
                if let Some(w) = self.worlds.get_mut(&aid) {
                    let alive: Vec<u8> = w.mobs.iter().filter(|m| m.hp > 0).map(|m| m.id).collect();
                    if !alive.is_empty() {
                        let pos = w.target_mob_id.and_then(|t| alive.iter().position(|&id| id == t)).map(|i| (i + 1) % alive.len()).unwrap_or(0);
                        w.target_mob_id = Some(alive[pos]);
                    }
                }
            }
            "waypoint" => self.queue_action(aid, OutgoingAction::EnterWaypoint),
            "zones" => self.queue_action(aid, OutgoingAction::RequestZones),
            "change_zone" => self.queue_action(aid, OutgoingAction::ChangeZone(arg.clamp(0, 29) as u8)),
            "use_item" => self.queue_action(aid, OutgoingAction::UseBagItem(arg.clamp(0, 255) as u8)),
            "revive_town" => self.queue_action(aid, OutgoingAction::Revive(true)),
            "revive_here" => self.queue_action(aid, OutgoingAction::Revive(false)),
            "close_dialog" => {
                if let Some(w) = self.worlds.get_mut(&aid) {
                    w.npc_dialog = None;
                }
            }
            "npc_choice" => {
                let nid = self.worlds.get(&aid).and_then(|w| w.npc_dialog.as_ref()).map(|d| d.npc_id).unwrap_or(0);
                if let Some(w) = self.worlds.get_mut(&aid) { w.npc_dialog = None; }
                self.queue_action(aid, OutgoingAction::NpcMenuChoice(nid, arg.clamp(0, 20) as u8, 0));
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

        // Global config
        let gc = &self.global_config;
        o.push_str(&format!(
            "\"global_config\":{{\"hp_min\":{},\"mp_min\":{},\"map_id\":{},\"zone_id\":{},\"range\":{},\"skill_slot\":{},\"flags\":{}}},",
            gc.hp_min, gc.mp_min, gc.map_id, gc.zone_id, gc.attack_range, gc.skill_slot, gc.flags
        ));

        // Accounts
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

        // Servers
        o.push_str("],\"servers\":[");
        for (i, s) in self.servers.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"host\":\"{}\",\"port\":{},\"server_type\":{},\"builtin\":{}}}",
                s.id, json_escape(&s.name), json_escape(&s.host), s.port, s.server_type, s.builtin
            ));
        }

        // Proxies
        o.push_str("],\"proxies\":[");
        for (i, p) in self.proxies.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"kind\":{},\"kind_str\":\"{}\",\"host\":\"{}\",\"port\":{},\"user\":\"{}\",\"ping\":{},\"status\":\"{}\"}}",
                p.id, json_escape(&p.name), p.kind as u8, p.kind.as_str(),
                json_escape(&p.host), p.port, json_escape(&p.user), p.last_ping_ms, json_escape(&p.last_status)
            ));
        }

        // Logs
        o.push_str("],\"logs\":[");
        let start = self.global_logs.len().saturating_sub(40);
        for (i, l) in self.global_logs.iter().skip(start).enumerate() {
            if i > 0 { o.push(','); }
            o.push('"');
            o.push_str(&json_escape(l));
            o.push('"');
        }
        o.push_str("]}");
        o
    }

    /// Emits rich live SceneDto ONLY for the currently viewed account (0 overhead when viewer closed).
    pub fn viewer_scene_json(&self) -> String {
        let Some(aid) = self.viewed_account_id else {
            return "null".into();
        };
        let Some(acc) = self.accounts.iter().find(|a| a.id == aid) else {
            return "null".into();
        };
        let Some(w) = self.worlds.get(&aid) else {
            return "null".into();
        };

        let mut o = String::with_capacity(8192);
        o.push('{');
        o.push_str(&format!(
            "\"account_id\":{},\"user\":\"{}\",\"auto\":{},\"gdl\":{},\"phase\":\"{}\",\"status\":\"{}\",\"ping\":{},\"rx\":{},\"tx\":{},",
            acc.id, json_escape(&acc.user), acc.auto_enabled, self.gdl_mode,
            w.phase.as_str(), json_escape(&w.status_text), w.ping_ms, w.packets_rx, w.packets_tx
        ));
        o.push_str(&format!(
            "\"map_id\":{},\"map_name\":\"{}\",\"tile_id\":{},\"bg_id\":{},\"zone_id\":{},\"target_mob_id\":{},",
            w.map_id, json_escape(&w.map_name), w.tile_id, w.bg_id, w.zone_id,
            w.target_mob_id.map(|v| v as i32).unwrap_or(-1)
        ));
        o.push_str(&format!(
            "\"me\":{{\"char_id\":{},\"name\":\"{}\",\"lv\":{},\"hp\":{},\"max_hp\":{},\"mp\":{},\"max_mp\":{},\"yen\":{},\"xu\":{},\"luong\":{},\"x\":{},\"y\":{},\"dir\":{},\"head\":{},\"sel_skill\":{},\"kills\":{}}},",
            w.char_id, json_escape(&w.char_name), w.level, w.hp, w.max_hp, w.mp, w.max_mp,
            w.yen, w.xu, w.luong, w.body.x, w.body.y, w.body.dir, w.head, w.selected_skill_idx, w.kills
        ));

        // Character slots
        o.push_str("\"char_slots\":[");
        for (i, c) in w.char_slots.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"name\":\"{}\",\"sect\":\"{}\",\"lv\":{},\"gender\":{},\"head\":{}}}",
                json_escape(&c.name), json_escape(&c.sect), c.level, c.gender, c.head
            ));
        }

        // Waypoints
        o.push_str("],\"waypoints\":[");
        for (i, wp) in w.waypoints.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"min_x\":{},\"min_y\":{},\"max_x\":{},\"max_y\":{}}}", wp.min_x, wp.min_y, wp.max_x, wp.max_y));
        }

        // Mobs
        o.push_str("],\"mobs\":[");
        for (i, m) in w.mobs.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"tid\":{},\"hp\":{},\"max_hp\":{},\"lv\":{},\"x\":{},\"y\":{},\"status\":{},\"is_boss\":{}}}",
                m.id, m.template_id, m.hp, m.max_hp, m.level, m.x, m.y, m.status, m.is_boss
            ));
        }

        // NPCs
        o.push_str("],\"npcs\":[");
        for (i, n) in w.npcs.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"id\":{},\"tid\":{},\"x\":{},\"y\":{}}}", n.id, n.template_id, n.x, n.y));
        }

        // Items
        o.push_str("],\"items\":[");
        for (i, it) in w.items.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"id\":{},\"tid\":{},\"x\":{},\"y\":{}}}", it.id, it.template_id, it.x, it.y));
        }

        // Other Players
        o.push_str("],\"players\":[");
        for (i, p) in w.other_players.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!(
                "{{\"id\":{},\"name\":\"{}\",\"lv\":{},\"x\":{},\"y\":{},\"dir\":{},\"head\":{}}}",
                p.char_id, json_escape(&p.name), p.level, p.x, p.y, p.dir, p.head
            ));
        }

        // Effects & FloatTexts
        o.push_str("],\"effects\":[");
        for (i, fx) in w.effects.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"kind\":{},\"x\":{},\"y\":{},\"life\":{}}}", fx.kind, fx.x, fx.y, fx.life));
        }
        o.push_str("],\"floats\":[");
        for (i, ft) in w.float_texts.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"x\":{},\"y\":{},\"text\":\"{}\",\"heal\":{},\"life\":{}}}", ft.x, ft.y, json_escape(&ft.text), ft.is_heal, ft.life));
        }

        // Skills, Bag, Zones, Chat, Logs
        o.push_str("],\"skills\":[");
        for (i, s) in w.skills.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&s.to_string());
        }
        o.push_str("],\"bag\":[");
        for (i, b) in w.bag.iter().enumerate() {
            if i > 0 { o.push(','); }
            o.push_str(&format!("{{\"idx\":{},\"tid\":{},\"qty\":{},\"lock\":{}}}", b.index, b.template_id, b.quantity, b.is_lock));
        }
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
