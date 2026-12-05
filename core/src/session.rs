//! Live multi-threaded NSO TCP session worker with 100% byte-faithful Teamobi/NSOVTIDOL login,
//! exact -32 extended framing, -28/-101 CLIENT_OK handshake, 30Hz Class_kd physics,
//! real vData/vMap/vSkill/vItem parsing, dynamic SmallImage fetching, and Auto Reconnect.

use std::collections::HashSet;
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use crate::bot::BotState;
use crate::gamedata::GameDataDb;
use crate::host::HostRuntime;
use crate::net::{NsoMessage, NsoTcpClient};
use crate::protocol::*;
use crate::shared::{FLAG_RECONNECT, ProtocolVersion};
use crate::world::{FloatText, LiveWorld, NpcDialogState, OtherPlayer, OutgoingAction, SessionPhase, VisualFx, ZoneEntry};

#[derive(Default)]
struct DataSyncState {
    expected: Option<(u8, u8, u8, u8)>,
    pending_mask: u8, // bit 0=data, 1=map, 2=skill, 3=item
    sent_client_ok: bool,
}

#[derive(Default)]
struct AssetFetchTracker {
    requested_imgs: HashSet<i32>,
    requested_mobs: HashSet<i16>,
}

fn make_numeric_random_token(account_id: u32) -> String {
    let mut seed: u64 = (account_id as u64).wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
    let mut out = String::with_capacity(12);
    for _ in 0..12 {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        let digit = ((seed >> 33) % 10) as u8;
        out.push((b'0' + digit) as char);
    }
    out
}

pub fn spawn_session_thread(host: Arc<Mutex<HostRuntime>>, account_id: u32, gen_id: u64) {
    thread::spawn(move || {
        let mut reconnect_attempt: u32 = 0;

        loop {
            let setup = {
                let Ok(mut h) = host.lock() else { return };
                if h.session_gen(account_id) != gen_id { return; }
                let Some(acc) = h.accounts.iter().find(|a| a.id == account_id).cloned() else { return };
                let Some(srv) = h.servers.iter().find(|s| s.id == acc.server_id).cloned() else {
                    h.set_world_error(account_id, "Không tìm thấy Server đã chọn".into());
                    return;
                };
                let proxy = if acc.proxy_id > 0 {
                    h.proxies.iter().find(|p| p.id == acc.proxy_id).cloned()
                } else {
                    None
                };
                let data_root = h.persistence.root.clone();
                if let Some(w) = h.worlds.get_mut(&account_id) {
                    w.is_map_preview = false;
                    w.phase = SessionPhase::Connecting;
                    w.status_text = match &proxy {
                        Some(p) => format!("Kết nối {}:{} qua {} {}:{}...", srv.host, srv.port, p.kind.as_str(), p.host, p.port),
                        None => format!("Đang kết nối {}:{}...", srv.host, srv.port),
                    };
                    w.push_log(format!("[NET] {}", w.status_text));
                }
                h.push_global_log(format!("[#{} {}] Kết nối {} ({}:{})", acc.id, acc.user, srv.name, srv.host, srv.port));
                (acc, srv, proxy, data_root)
            };

            let (acc, srv, proxy, data_root) = setup;
            let t0 = Instant::now();
            let client_res = NsoTcpClient::connect_and_handshake(&srv.host, srv.port, proxy.as_ref(), 9000);

            let mut client = match client_res {
                Ok(c) => {
                    reconnect_attempt = 0;
                    let ping = t0.elapsed().as_millis() as i32;
                    if let Ok(mut h) = host.lock() {
                        if let Some(w) = h.worlds.get_mut(&account_id) {
                            w.phase = SessionPhase::Auth;
                            w.ping_ms = ping;
                            w.status_text = format!("Đã mã hóa XOR ({}ms) · Đang đăng nhập...", ping);
                            w.push_log(format!("[XOR] Handshake -27 OK ({}ms) · Login v{} (type={})", ping, acc.version.short_code(), srv.server_type));
                        }
                    }
                    c
                }
                Err(e) => {
                    let should_retry = {
                        let Ok(mut h) = host.lock() else { return };
                        if h.session_gen(account_id) != gen_id { return; }
                        let msg = format!("Lỗi kết nối: {}", e);
                        h.set_world_error(account_id, msg.clone());
                        h.push_global_log(format!("[#{} {}] {}", acc.id, acc.user, msg));
                        h.accounts.iter().find(|a| a.id == account_id).map(|a| a.config.has(FLAG_RECONNECT)).unwrap_or(false)
                    };
                    if should_retry {
                        reconnect_attempt = (reconnect_attempt + 1).min(5);
                        let wait_sec = 4 * reconnect_attempt as u64;
                        if let Ok(mut h) = host.lock() {
                            if let Some(w) = h.worlds.get_mut(&account_id) {
                                w.status_text = format!("Lỗi kết nối · Tự thử lại sau {}s...", wait_sec);
                            }
                        }
                        for _ in 0..(wait_sec * 5) {
                            thread::sleep(Duration::from_millis(200));
                            if host.lock().map(|h| h.session_gen(account_id) != gen_id).unwrap_or(true) {
                                return;
                            }
                        }
                        continue;
                    }
                    return;
                }
            };

            // Exact Class_hj.a() sequence: CLIENT_INFO (-29/-125) then LOGIN (-29/-127) with 12-digit numeric random token!
            let token = make_numeric_random_token(acc.id);
            let _ = client.send(&build_client_info(acc.version));
            let _ = client.send(&build_login(&acc.user, &acc.pass, acc.version, &token, srv.server_type));
            if let Ok(mut h) = host.lock() {
                if let Some(w) = h.worlds.get_mut(&account_id) {
                    w.packets_tx += 2;
                    w.push_log(format!("[TX] CLIENT_INFO + LOGIN user='{}' ver={}", acc.user, acc.version.version_string()));
                }
            }

            let mut sync_state = DataSyncState::default();
            let mut asset_tracker = AssetFetchTracker::default();
            let mut bot = BotState::default();
            let mut last_phys_tick = Instant::now();
            let mut last_bot_tick = Instant::now();
            let mut disconnect_requested = false;
            let mut conn_lost_msg: Option<String> = None;

            loop {
                let pending_actions: Vec<OutgoingAction> = {
                    let Ok(mut h) = host.lock() else { return };
                    if h.session_gen(account_id) != gen_id { return; }
                    let mut out = h.drain_actions(account_id);

                    let (auto_on, cfg, map_id) = h.accounts.iter().find(|a| a.id == account_id)
                        .map(|a| (a.auto_enabled, a.config.clone(), h.worlds.get(&account_id).map(|w| w.map_id).unwrap_or(10)))
                        .unwrap_or((false, Default::default(), 10));
                    let map = h.maps.get_or_default(map_id);

                    // 30Hz (33ms) exact Class_kd.java Ninja terrain physics & SkillPaint/Projectile animation!
                    if last_phys_tick.elapsed() >= Duration::from_millis(33) {
                        last_phys_tick = Instant::now();
                        let host_ref = &mut *h;
                        let db = &host_ref.gamedata;
                        if let Some(w) = host_ref.worlds.get_mut(&account_id) {
                            w.step_combat_visuals(db);
                            let phys_acts = w.step_local_physics(&map);
                            out.extend(phys_acts);
                        }
                    }

                    // 10Hz real BotRunner + visual decay
                    if last_bot_tick.elapsed() >= Duration::from_millis(100) {
                        last_bot_tick = Instant::now();
                        let host_ref = &mut *h;
                        let db = &host_ref.gamedata;
                        if let Some(w) = host_ref.worlds.get_mut(&account_id) {
                            w.decay_visuals();
                            if auto_on && w.phase == SessionPhase::InGame {
                                bot.step(w, &cfg, &map, db, &mut out);
                            }
                        }
                    }
                    out
                };

                for act in pending_actions {
                    match act {
                        OutgoingAction::Disconnect => {
                            disconnect_requested = true;
                            break;
                        }
                        OutgoingAction::SelectChar(name) => {
                            let _ = client.send(&build_select_char(&name));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    w.packets_tx += 1;
                                    w.status_text = format!("Đang vào nhân vật {}...", name);
                                    w.push_log(format!("[TX] Chọn nhân vật '{}'", name));
                                }
                            }
                        }
                        OutgoingAction::MoveTo(x, y) => {
                            let _ = client.send(&build_move(x, y));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_tx += 1; }
                            }
                        }
                        OutgoingAction::AttackMobs(mobs) => {
                            if !mobs.is_empty() {
                                let _ = client.send(&build_attack_mobs(&mobs));
                                if let Ok(mut h) = host.lock() {
                                    let host_ref = &mut *h;
                                    let db = &host_ref.gamedata;
                                    if let Some(w) = host_ref.worlds.get_mut(&account_id) {
                                        w.packets_tx += 1;
                                        let sid = w.skills.get(w.selected_skill_idx).copied().unwrap_or(-1);
                                        let kind = (w.selected_skill_idx % 5) as u8;
                                        if let Some(m) = w.mobs.iter().find(|x| x.id == mobs[0]) {
                                            let (mid, mx, my) = (m.id, m.x, m.y);
                                            w.trigger_skill_cast(db, sid, kind, Some(mid), (mx, my));
                                        }
                                    }
                                }
                            }
                        }
                        OutgoingAction::SelectSkill(sid) => { let _ = client.send(&build_select_skill(sid)); }
                        OutgoingAction::UseSkillSelf(sid) => {
                            let _ = client.send(&build_use_skill_self(sid));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    w.packets_tx += 1;
                                    let (px, py, dir) = (w.body.x, w.body.y, w.body.dir);
                                    w.effects.push(VisualFx { kind: 4, eff_id: 0, x: px, y: py - 24, dir, age: 0, life: 12 });
                                }
                            }
                        }
                        OutgoingAction::PickItem(iid) => { let _ = client.send(&build_pick_item(iid)); }
                        OutgoingAction::UseBagItem(idx) => { let _ = client.send(&build_use_item(idx)); }
                        OutgoingAction::ChangeZone(z) => { let _ = client.send(&build_change_zone(z, -1)); }
                        OutgoingAction::RequestZones => { let _ = client.send(&build_request_zones()); }
                        OutgoingAction::EnterWaypoint => { let _ = client.send(&build_enter_waypoint()); }
                        OutgoingAction::OpenNpc(nid) => { let _ = client.send(&build_open_npc(nid)); }
                        OutgoingAction::NpcMenuChoice(nid, m, s) => { let _ = client.send(&build_npc_menu_choice(nid, m, s)); }
                        OutgoingAction::Revive(to_town) => {
                            if to_town { let _ = client.send(&build_revive_town()); }
                            else { let _ = client.send(&build_revive_here()); }
                        }
                        OutgoingAction::ChatMap(txt) => {
                            let _ = client.send(&build_chat_map(&txt));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    let cname = w.char_name.clone();
                                    w.push_chat(format!("{}: {}", cname, txt));
                                }
                            }
                        }
                        OutgoingAction::PartyInvite(name) => { let _ = client.send(&build_party_invite(&name)); }
                        OutgoingAction::PartyAccept(cid) => { let _ = client.send(&build_party_accept(cid)); }
                    }
                }
                if disconnect_requested {
                    client.shutdown();
                    if let Ok(mut h) = host.lock() {
                        if let Some(w) = h.worlds.get_mut(&account_id) {
                            w.reset_to_offline("Đã ngắt kết nối".into(), SessionPhase::Offline);
                        }
                    }
                    return;
                }

                let mut read_any = false;
                for _ in 0..32 {
                    match client.try_recv() {
                        Ok(Some(msg)) => {
                            read_any = true;
                            let followups = handle_incoming_packet(
                                &host, account_id, acc.version, &acc.char_name, &data_root,
                                &mut sync_state, &mut asset_tracker, msg.cmd, &msg.payload,
                            );
                            for fmsg in followups {
                                let _ = client.send(&fmsg);
                                if let Ok(mut h) = host.lock() {
                                    if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_tx += 1; }
                                }
                            }
                        }
                        Ok(None) => break,
                        Err(e) => {
                            conn_lost_msg = Some(format!("Mất kết nối TCP: {}", e));
                            break;
                        }
                    }
                }

                if let Some(err_str) = conn_lost_msg {
                    let should_retry = {
                        let Ok(mut h) = host.lock() else { return };
                        if h.session_gen(account_id) != gen_id { return; }
                        if let Some(w) = h.worlds.get_mut(&account_id) {
                            w.reset_to_offline(err_str.clone(), SessionPhase::Error);
                            w.push_log(format!("[NET] {}", err_str));
                        }
                        h.push_global_log(format!("[#{} {}] {}", acc.id, acc.user, err_str));
                        h.accounts.iter().find(|a| a.id == account_id).map(|a| a.config.has(FLAG_RECONNECT)).unwrap_or(false)
                    };
                    if should_retry {
                        reconnect_attempt = (reconnect_attempt + 1).min(5);
                        let wait_sec = 4 * reconnect_attempt as u64;
                        for _ in 0..(wait_sec * 5) {
                            thread::sleep(Duration::from_millis(200));
                            if host.lock().map(|h| h.session_gen(account_id) != gen_id).unwrap_or(true) {
                                return;
                            }
                        }
                        break;
                    }
                    return;
                }

                if !read_any {
                    thread::sleep(Duration::from_millis(10));
                }
            }
        }
    });
}

fn maybe_finish_data_sync(sync: &mut DataSyncState, h: &mut HostRuntime, account_id: u32, replies: &mut Vec<NsoMessage>) {
    if sync.sent_client_ok {
        return;
    }
    let all_done = sync.pending_mask == 0
        || sync.expected.map(|(vd, vm, vs, vi)| h.gamedata.has_all_versions(vd, vm, vs, vi)).unwrap_or(false);
    if all_done {
        sync.sent_client_ok = true;
        // CRITICAL: Exact Class_hj.aa() = CMD_NOT_MAP (-28) sub -101 (CLIENT_OK)!
        // Without this packet, the NSO server NEVER sends CharList (-28/-126)!
        replies.push(build_client_ok());
        if let Some(w) = h.worlds.get_mut(&account_id) {
            w.status_text = "Đã đồng bộ dữ liệu · Đang nhận danh sách nhân vật...".into();
            w.push_log("[TX] Gửi CLIENT_OK (-28/-101) -> chờ danh sách nhân vật!".into());
        }
    }
}

fn queue_missing_small_img(
    img_id: i16,
    db: &GameDataDb,
    data_root: &Path,
    tracker: &mut AssetFetchTracker,
    replies: &mut Vec<NsoMessage>,
    budget: &mut usize,
) {
    if img_id < 0 || *budget == 0 {
        return;
    }
    if db.resolve_small_img(img_id).is_some() {
        return;
    }
    let id32 = img_id as i32;
    if !tracker.requested_imgs.insert(id32) {
        return;
    }
    if data_root.join("cache").join("img").join(format!("{}.png", id32)).exists() {
        return;
    }
    *budget -= 1;
    replies.push(build_request_small_image(id32));
}

fn queue_missing_part_imgs(
    part_id: i16,
    db: &GameDataDb,
    data_root: &Path,
    tracker: &mut AssetFetchTracker,
    replies: &mut Vec<NsoMessage>,
    budget: &mut usize,
) {
    if part_id < 0 || *budget == 0 {
        return;
    }
    for slot in 0usize..=10 {
        if *budget == 0 { break; }
        if let Some((img_id, _, _, rect)) = db.resolve_part_frame(part_id, slot) {
            if rect.is_none() {
                queue_missing_small_img(img_id, db, data_root, tracker, replies, budget);
            }
        }
    }
}

fn queue_missing_world_assets(
    w: &LiveWorld,
    db: &GameDataDb,
    data_root: &Path,
    is_new_proto: bool,
    tracker: &mut AssetFetchTracker,
    replies: &mut Vec<NsoMessage>,
) {
    let mut mob_budget = 14usize;
    for m in &w.mobs {
        if mob_budget == 0 { break; }
        if m.template_id < 0 { continue; }
        if !tracker.requested_mobs.insert(m.template_id) { continue; }
        let p0 = data_root.join("cache").join("mob").join(format!("{}_0.png", m.template_id));
        let need_atlas = (m.template_id >= 98 || m.is_boss) && !db.mob_sprites.contains_key(&m.template_id);
        if p0.exists() && !need_atlas { continue; }
        mob_budget -= 1;
        replies.push(build_request_mob_data(m.template_id, is_new_proto));
    }

    let mut img_budget = 48usize;
    for pid in [w.head, w.body_part, w.leg_part, w.weapon_part] {
        queue_missing_part_imgs(pid, db, data_root, tracker, replies, &mut img_budget);
    }
    for npc in &w.npcs {
        if let Some((h, b, l)) = db.npc_parts(npc.template_id) {
            for pid in [h, b, l] {
                queue_missing_part_imgs(pid, db, data_root, tracker, replies, &mut img_budget);
            }
        }
    }
    for p in &w.other_players {
        for pid in [p.head, p.body, p.leg, p.weapon] {
            queue_missing_part_imgs(pid, db, data_root, tracker, replies, &mut img_budget);
        }
    }
    for &sid in &w.skills {
        if let Some(sk) = db.skill_info(sid) {
            queue_missing_small_img(sk.icon_id, db, data_root, tracker, replies, &mut img_budget);
        }
        for eff_img in db.collect_skill_img_ids(sid) {
            queue_missing_small_img(eff_img, db, data_root, tracker, replies, &mut img_budget);
        }
    }
    for it in &w.items {
        if let Some(info) = db.item_info(it.template_id) {
            queue_missing_small_img(info.icon_id, db, data_root, tracker, replies, &mut img_budget);
        }
    }
    for b in &w.bag {
        if let Some(info) = db.item_info(b.template_id) {
            queue_missing_small_img(info.icon_id, db, data_root, tracker, replies, &mut img_budget);
        }
    }
}

fn handle_incoming_packet(
    host: &Arc<Mutex<HostRuntime>>,
    account_id: u32,
    version: ProtocolVersion,
    preferred_char: &str,
    data_root: &Path,
    sync: &mut DataSyncState,
    tracker: &mut AssetFetchTracker,
    cmd: i8,
    payload: &[u8],
) -> Vec<NsoMessage> {
    let mut replies = Vec::new();
    let Ok(mut h) = host.lock() else { return replies };
    let mut global_note: Option<String> = None;
    // Exact Class_cn.i(): V217 (ed=1) and V251 (ed=2) both use 16-bit mob template IDs; only V188 (ed=0) uses 8-bit!
    let is_new_proto = version != ProtocolVersion::V188;

    // 1. Handle shared GameData packets (-28 / -123, -122, -121, -120, -119) -> triggers CLIENT_OK (-28/-101)!
    if cmd == CMD_NOT_MAP {
        let sub = payload.first().copied().unwrap_or(0) as i8;
        match sub {
            SUB_DATA_VERSIONS => {
                let vd = payload.get(1).copied().unwrap_or(0);
                let vm = payload.get(2).copied().unwrap_or(0);
                let vs = payload.get(3).copied().unwrap_or(0);
                let vi = payload.get(4).copied().unwrap_or(0);
                sync.expected = Some((vd, vm, vs, vi));
                sync.pending_mask = 0;
                sync.sent_client_ok = false;

                if h.gamedata.v_data != Some(vd) || h.gamedata.small_imgs.is_empty() {
                    sync.pending_mask |= 1 << 0;
                    replies.push(build_request_data(SUB_UPDATE_DATA));
                }
                if h.gamedata.v_map != Some(vm) || h.gamedata.map_names.is_empty() {
                    sync.pending_mask |= 1 << 1;
                    replies.push(build_request_data(SUB_UPDATE_MAP));
                }
                if h.gamedata.v_skill != Some(vs) || h.gamedata.skills_by_id.is_empty() {
                    sync.pending_mask |= 1 << 2;
                    replies.push(build_request_data(SUB_UPDATE_SKILL));
                }
                if h.gamedata.v_item != Some(vi) || h.gamedata.item_templates.is_empty() {
                    sync.pending_mask |= 1 << 3;
                    replies.push(build_request_data(SUB_UPDATE_ITEM));
                }

                if let Some(w) = h.worlds.get_mut(&account_id) {
                    w.packets_rx += 1;
                    w.status_text = if sync.pending_mask == 0 {
                        "Đã có cache dữ liệu · Đang tải nhân vật...".into()
                    } else {
                        "Đang tải vData/vMap/vSkill/vItem từ Server...".into()
                    };
                    w.push_log(format!(
                        "[DATA] Server versions: d={} m={} s={} i={} (need mask={:#04b})",
                        vd, vm, vs, vi, sync.pending_mask
                    ));
                }
                maybe_finish_data_sync(sync, &mut h, account_id, &mut replies);
                return replies;
            }
            SUB_UPDATE_DATA => {
                h.gamedata.parse_vdata_packet(payload);
                let _ = std::fs::write(data_root.join("cache").join("data").join("sub_-122.bin"), payload);
                sync.pending_mask &= !(1 << 0);
                let msg = format!(
                    "[DATA] Nạp {} SmallImg, {} Part, {} SkillPaint, {} Effect, {} Arrow!",
                    h.gamedata.small_imgs.len(), h.gamedata.parts.len(),
                    h.gamedata.skill_paints.len(), h.gamedata.effects.len(), h.gamedata.arrows.len()
                );
                if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_rx += 1; w.push_log(msg.clone()); }
                h.push_global_log(msg);
                maybe_finish_data_sync(sync, &mut h, account_id, &mut replies);
                return replies;
            }
            SUB_UPDATE_MAP => {
                h.gamedata.parse_vmap_packet(payload, is_new_proto);
                let _ = std::fs::write(data_root.join("cache").join("data").join("sub_-121.bin"), payload);
                sync.pending_mask &= !(1 << 1);
                let msg = format!("[DATA] Nạp {} Map + {} NPC + {} Quái thật!", h.gamedata.map_names.len(), h.gamedata.npc_templates.len(), h.gamedata.mob_templates.len());
                if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_rx += 1; w.push_log(msg.clone()); }
                h.push_global_log(msg);
                maybe_finish_data_sync(sync, &mut h, account_id, &mut replies);
                return replies;
            }
            SUB_UPDATE_SKILL => {
                h.gamedata.parse_vskill_packet(payload);
                let _ = std::fs::write(data_root.join("cache").join("data").join("sub_-120.bin"), payload);
                sync.pending_mask &= !(1 << 2);
                let msg = format!("[DATA] Nạp {} Skill thật!", h.gamedata.skills_by_id.len());
                if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_rx += 1; w.push_log(msg.clone()); }
                h.push_global_log(msg);
                maybe_finish_data_sync(sync, &mut h, account_id, &mut replies);
                return replies;
            }
            SUB_UPDATE_ITEM => {
                h.gamedata.parse_vitem_packet(payload);
                let _ = std::fs::write(data_root.join("cache").join("data").join("sub_-119.bin"), payload);
                sync.pending_mask &= !(1 << 3);
                let msg = format!("[DATA] Nạp {} Vật phẩm thật!", h.gamedata.item_templates.len());
                if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_rx += 1; w.push_log(msg.clone()); }
                h.push_global_log(msg);
                maybe_finish_data_sync(sync, &mut h, account_id, &mut replies);
                return replies;
            }
            _ => {}
        }
    }

    // 2. Parse ME_LOAD_ALL (-30/-127) with read access to h.gamedata
    if cmd == CMD_SUB_COMMAND {
        let sub = payload.first().copied().unwrap_or(0) as i8;
        if sub == SUB_ME_LOAD_ALL {
            let parsed = parse_me_load_all(payload, &h.gamedata);
            if let Some(me) = parsed {
                if let Some(w) = h.worlds.get_mut(&account_id) {
                    w.packets_rx += 1;
                    w.char_id = me.char_id;
                    if !me.name.is_empty() { w.char_name = me.name.clone(); }
                    w.gender = me.gender;
                    w.head = me.head;
                    if me.body_part >= 0 { w.body_part = me.body_part; }
                    if me.leg_part >= 0 { w.leg_part = me.leg_part; }
                    if me.weapon_part >= 0 { w.weapon_part = me.weapon_part; }
                    w.speed = me.speed;
                    if me.level > 0 { w.level = me.level; }
                    w.clan = me.clan;
                    w.max_hp = me.max_hp;
                    w.hp = me.hp;
                    w.max_mp = me.max_mp;
                    w.mp = me.mp;
                    w.exp = me.exp;
                    w.skills = me.skills;
                    w.yen = me.yen;
                    w.xu = me.xu;
                    w.luong = me.luong;
                    w.bag = me.bag;
                    w.push_log(format!(
                        "[ME] {} Lv.{} · HP {}/{} · MP {}/{} · Yên {} · {} skill · {} túi",
                        w.char_name, w.level, w.hp, w.max_hp, w.mp, w.max_mp, w.yen, w.skills.len(), w.bag.len()
                    ));
                    if let Some(&first_skill) = w.skills.first() {
                        replies.push(build_select_skill(first_skill));
                    }
                }
                if let Some(w_ref) = h.worlds.get(&account_id) {
                    queue_missing_world_assets(w_ref, &h.gamedata, data_root, is_new_proto, tracker, &mut replies);
                }
            } else if let Some(w) = h.worlds.get_mut(&account_id) {
                w.packets_rx += 1;
                w.push_log(format!("[ME] Nhận gói -30/-127 ({} bytes)", payload.len()));
            }
            return replies;
        }
    }

    // 3. Handle all per-account world & gameplay packets
    let mut should_scan_assets = false;
    let mut pending_mob_atlas: Option<(i16, crate::gamedata::MobSpriteDef)> = None;
    if let Some(w) = h.worlds.get_mut(&account_id) {
        w.packets_rx += 1;
        match cmd {
            CMD_NOT_MAP => {
                let sub = payload.first().copied().unwrap_or(0) as i8;
                match sub {
                    SUB_SELECT_CHAR => {
                        if let Some(chars) = parse_char_list(payload) {
                            w.char_slots = chars.clone();
                            w.phase = SessionPhase::CharSelect;
                            if chars.is_empty() {
                                w.status_text = "Tài khoản chưa tạo nhân vật trên Server này".into();
                                w.push_log("[CHAR] Danh sách nhân vật trống (0 NV)".into());
                            } else {
                                let target = if !preferred_char.is_empty() {
                                    chars.iter().find(|c| c.name.eq_ignore_ascii_case(preferred_char)).unwrap_or(&chars[0])
                                } else {
                                    &chars[0]
                                };
                                w.char_name = target.name.clone();
                                w.level = target.level as u16;
                                w.head = target.head;
                                w.body_part = target.body;
                                w.leg_part = target.leg;
                                w.weapon_part = target.weapon;
                                w.status_text = format!("Đang vào NV {} (Lv.{})...", target.name, target.level);
                                w.push_log(format!("[CHAR] Nhận {} NV · Tự chọn '{}' Lv.{}", chars.len(), target.name, target.level));
                                replies.push(build_select_char(&target.name));
                                global_note = Some(format!("[#{}] Chọn NV {} (Lv.{})", account_id, target.name, target.level));
                                should_scan_assets = true;
                            }
                        }
                    }
                    SUB_SMALL_IMAGE => {
                        if let Some((img_id, bytes)) = parse_small_image(payload) {
                            let _ = std::fs::write(data_root.join("cache").join("img").join(format!("{}.png", img_id)), &bytes);
                        }
                    }
                    SUB_MOB_DATA => {
                        if let Some((tid, frames, atlas_opt)) = parse_mob_data(payload) {
                            let mob_dir = data_root.join("cache").join("mob");
                            for (idx, png) in frames.iter().enumerate() {
                                let _ = std::fs::write(mob_dir.join(format!("{}_{}.png", tid, idx)), png);
                            }
                            if let Some(atlas) = atlas_opt {
                                pending_mob_atlas = Some((tid, atlas));
                            }
                            w.push_log(format!("[MOB] Đã tải sprite quái #{} ({} PNG thật)", tid, frames.len()));
                        }
                    }
                    _ => {}
                }
            }
            CMD_MAP_CLEAR => {
                w.mobs.clear();
                w.items.clear();
                w.other_players.clear();
                w.npcs.clear();
                w.waypoints.clear();
                w.target_mob_id = None;
            }
            CMD_MAP_INFO => {
                if let Some(info) = parse_map_info(payload, is_new_proto) {
                    w.phase = SessionPhase::InGame;
                    w.is_map_preview = false;
                    w.map_id = info.map_id;
                    w.tile_id = info.tile_id.clamp(1, 5);
                    w.bg_id = info.bg_id;
                    w.map_name = info.map_name.clone();
                    w.zone_id = info.zone_id;
                    w.body.x = info.player_x;
                    w.body.y = info.player_y;
                    w.body.vx = 0;
                    w.body.vy = 0;
                    w.body.on_ground = true;
                    w.body.jump_count = 0;
                    w.last_sent_x = info.player_x;
                    w.last_sent_y = info.player_y;
                    w.walk_target = None;
                    w.waypoints = info.waypoints;
                    w.mobs = info.mobs;
                    w.npcs = info.npcs;
                    w.items = info.items;
                    w.other_players.clear();
                    w.target_mob_id = w.mobs.first().map(|m| m.id);
                    w.status_text = format!("Online · {} K{}", w.map_name, w.zone_id);
                    let log_msg = format!(
                        "[MAP] {} (ID {}) K{} · tile={} bg={} · {} quái · {} NPC · {} đồ",
                        w.map_name, w.map_id, w.zone_id, w.tile_id, w.bg_id,
                        w.mobs.len(), w.npcs.len(), w.items.len()
                    );
                    w.push_log(log_msg.clone());
                    global_note = Some(format!("[#{}] {}", account_id, log_msg));
                    should_scan_assets = true;
                } else {
                    w.push_log(format!("[MAP] Lỗi giải mã MAP_INFO -18 ({} bytes, new_proto={})", payload.len(), is_new_proto));
                }
            }
            CMD_MOVE => {
                let mut r = NsoReader::new(payload);
                if let (Some(cid), Some(x), Some(y)) = (r.read_i32(), r.read_i16(), r.read_i16()) {
                    if cid == w.char_id {
                        w.body.x = x as i32;
                        w.body.y = y as i32;
                    } else if let Some(p) = w.other_players.iter_mut().find(|o| o.char_id == cid) {
                        p.dir = if (x as i32) >= p.x { 1 } else { -1 };
                        p.x = x as i32;
                        p.y = y as i32;
                    }
                }
            }
            CMD_PLAYER_LEAVE => {
                let mut r = NsoReader::new(payload);
                if let Some(cid) = r.read_i32() {
                    w.other_players.retain(|p| p.char_id != cid);
                }
            }
            CMD_PLAYER_ADD => {
                let mut r = NsoReader::new(payload);
                if let Some(cid) = r.read_i32() {
                    let _status = r.read_i8();
                    let _gender = r.read_i8();
                    let head = r.read_i16().unwrap_or(0);
                    let _speed = r.read_i8();
                    let name = r.read_utf().unwrap_or_else(|| format!("Ninja#{}", cid));
                    let hp = r.read_i32().unwrap_or(100);
                    let max_hp = r.read_i32().unwrap_or(100).max(1);
                    let level = r.read_u8().unwrap_or(1) as u16;
                    let weapon = r.read_i16().unwrap_or(-1);
                    let body = r.read_i16().unwrap_or(-1);
                    let leg = r.read_i16().unwrap_or(-1);
                    let _ct = r.read_i8();
                    let x = r.read_i16().unwrap_or(w.body.x as i16) as i32;
                    let y = r.read_i16().unwrap_or(w.body.y as i16) as i32;
                    if cid != w.char_id {
                        w.other_players.retain(|p| p.char_id != cid);
                        w.other_players.push(OtherPlayer {
                            char_id: cid, name, level, hp, max_hp, x, y, dir: 1, head, body, leg, weapon,
                        });
                        should_scan_assets = true;
                    }
                }
            }
            CMD_MOB_LIVE => {
                let mut r = NsoReader::new(payload);
                if let Some(mid) = r.read_u8() {
                    let _sys = r.read_i8();
                    let lvl_boss = r.read_i8().unwrap_or(0);
                    let max_hp = r.read_i32().unwrap_or(0);
                    let is_boss = r.read_bool().unwrap_or(false);
                    if let Some(m) = w.mobs.iter_mut().find(|x| x.id == mid) {
                        if max_hp > 0 { m.max_hp = max_hp; }
                        m.hp = m.max_hp;
                        m.status = 5;
                        m.level_boss = lvl_boss;
                        m.is_boss = is_boss;
                    }
                }
            }
            CMD_MOB_ATTACK_ME => {
                let mut r = NsoReader::new(payload);
                let _mid = r.read_u8();
                if let Some(hp_dmg) = r.read_i32() {
                    let mp_dmg = r.read_i32().unwrap_or(0);
                    if hp_dmg > 0 {
                        w.hp = (w.hp - hp_dmg).max(0);
                        let (px, py) = (w.body.x, w.body.y);
                        w.float_texts.push(FloatText { x: px, y: py - 44, text: format!("-{}", hp_dmg), is_heal: false, life: 14 });
                    }
                    if mp_dmg > 0 {
                        w.mp = (w.mp - mp_dmg).max(0);
                    }
                }
            }
            CMD_MOB_HIT => {
                let mut r = NsoReader::new(payload);
                if let (Some(mid), Some(hp_now)) = (r.read_u8(), r.read_i32()) {
                    let dmg = r.read_i32().unwrap_or(0);
                    let mut hit_pos = None;
                    if let Some(m) = w.mobs.iter_mut().find(|x| x.id == mid) {
                        let dealt = if dmg > 0 { dmg } else { (m.hp - hp_now).max(0) };
                        m.hp = hp_now.max(0);
                        hit_pos = Some((m.x, m.y, dealt));
                    }
                    if let Some((mx, my, dealt)) = hit_pos {
                        w.mob_hit_ticks.insert(mid, 6);
                        w.effects.push(VisualFx { kind: (w.selected_skill_idx % 5) as u8, eff_id: 0, x: mx, y: my - 18, dir: w.body.dir, age: 0, life: 8 });
                        if dealt > 0 {
                            w.float_texts.push(FloatText { x: mx, y: my - 40, text: format!("-{}", dealt), is_heal: false, life: 15 });
                        }
                    }
                }
            }
            CMD_MOB_DIE => {
                let mut r = NsoReader::new(payload);
                if let Some(mid) = r.read_u8() {
                    let mut die_pos = None;
                    if let Some(m) = w.mobs.iter_mut().find(|x| x.id == mid) {
                        m.hp = 0;
                        m.status = 0;
                        die_pos = Some((m.x, m.y));
                        w.kills += 1;
                    }
                    if let Some((mx, my)) = die_pos {
                        w.effects.push(VisualFx { kind: 4, eff_id: 0, x: mx, y: my - 18, dir: 1, age: 0, life: 10 });
                    }
                }
            }
            CMD_ITEM_DROP => {
                let mut r = NsoReader::new(payload);
                if let (Some(iid), Some(tid), Some(x), Some(y)) = (r.read_i16(), r.read_i16(), r.read_i16(), r.read_i16()) {
                    w.items.retain(|it| it.id != iid);
                    w.items.push(ParsedItemMap { id: iid, template_id: tid, x: x as i32, y: y as i32 });
                    should_scan_assets = true;
                }
            }
            CMD_ITEM_REMOVE | CMD_PICK_ITEM => {
                let mut r = NsoReader::new(payload);
                if let Some(iid) = r.read_i16() {
                    w.items.retain(|it| it.id != iid);
                }
            }
            CMD_HP_UPDATE => {
                let mut r = NsoReader::new(payload);
                if let Some(hp) = r.read_i32() {
                    let diff = hp - w.hp;
                    w.hp = hp.max(0);
                    if diff > 0 {
                        let (px, py) = (w.body.x, w.body.y);
                        w.float_texts.push(FloatText { x: px, y: py - 46, text: format!("+{} HP", diff), is_heal: true, life: 14 });
                    }
                }
            }
            CMD_MP_UPDATE => {
                let mut r = NsoReader::new(payload);
                if let Some(mp) = r.read_i32() { w.mp = mp.max(0); }
            }
            CMD_PLAYER_DIE => {
                let mut r = NsoReader::new(payload);
                if let Some(cid) = r.read_i32() {
                    if cid == w.char_id {
                        w.hp = 0;
                        w.anim_state = 5;
                        w.push_log("[DEAD] Nhân vật đã tử nạn!".into());
                    }
                }
            }
            CMD_ZONE_LIST => {
                let mut r = NsoReader::new(payload);
                if let Some(cnt) = r.read_u8() {
                    let mut list = Vec::with_capacity(cnt as usize);
                    for zid in 0..cnt {
                        let players = r.read_u8().unwrap_or(0);
                        list.push(ZoneEntry { zone_id: zid, players, max_players: 20 });
                    }
                    w.zones = list;
                }
            }
            CMD_NPC_CHAT => {
                // Exact Class_at.java:8116 (CMD 38 = overhead NPC bubble, NEVER a modal dialog!).
                // Also suppress Teamobi's Avatar Musik / promo spam just like VTMobilePolicy!
                let mut r = NsoReader::new(payload);
                let npc_id = r.read_i16().unwrap_or(0);
                let text = r.read_utf().unwrap_or_default();
                let low = text.to_lowercase();
                let is_promo = low.contains("avatar musik")
                    || low.contains("nơi này có anh")
                    || low.contains("noi nay co anh")
                    || low.contains("love is...")
                    || low.contains("[quảng cáo]");
                if !text.is_empty() && !is_promo {
                    w.push_log(format!("[NPC #{}] {}", npc_id, text));
                }
            }
            CMD_NPC_MENU_OPEN => {
                let mut r = NsoReader::new(payload);
                let npc_id = r.read_u8().unwrap_or(0);
                let mut opts = Vec::new();
                while let Some(s) = r.read_utf() {
                    opts.push(s);
                    if opts.len() >= 12 { break; }
                }
                w.npc_dialog = Some(NpcDialogState {
                    npc_id,
                    title: format!("Menu NPC #{}", npc_id),
                    text: "Chọn chức năng:".into(),
                    options: opts,
                });
            }
            CMD_CHAT_MAP => {
                let mut r = NsoReader::new(payload);
                let cid = r.read_i32().unwrap_or(0);
                if let Some(txt) = r.read_utf() {
                    let sender = if cid == w.char_id {
                        w.char_name.clone()
                    } else {
                        w.other_players.iter().find(|p| p.char_id == cid).map(|p| p.name.clone()).unwrap_or_else(|| format!("#{}", cid))
                    };
                    w.push_chat(format!("{}: {}", sender, txt));
                }
            }
            CMD_SERVER_INFO | CMD_SERVER_ADD_CHAT => {
                let mut r = NsoReader::new(payload);
                if let Some(txt) = r.read_utf() {
                    w.push_chat(format!("[HT] {}", txt));
                    w.push_log(format!("[HT] {}", txt));
                }
            }
            CMD_ALERT_DIALOG => {
                let mut r = NsoReader::new(payload);
                if let Some(alert) = r.read_utf() {
                    w.status_text = alert.clone();
                    w.push_chat(format!("[Server] {}", alert));
                    w.push_log(format!("[ALERT] {}", alert));
                    global_note = Some(format!("[SV #{}] {}", account_id, alert));
                }
            }
            CMD_NOT_LOGIN => {
                let sub = payload.first().copied().unwrap_or(0) as i8;
                let mut r = NsoReader::new(&payload[1.min(payload.len())..]);
                if let Some(txt) = r.read_utf() {
                    if !txt.is_empty() {
                        w.status_text = txt.clone();
                        w.push_log(format!("[LOGIN sub={}] {}", sub, txt));
                        global_note = Some(format!("[LOGIN #{}] {}", account_id, txt));
                    }
                }
            }
            _ => {}
        }
    }

    if let Some((tid, atlas)) = pending_mob_atlas {
        h.gamedata.mob_sprites.insert(tid, atlas);
    }
    if should_scan_assets {
        if let Some(w_ref) = h.worlds.get(&account_id) {
            queue_missing_world_assets(w_ref, &h.gamedata, data_root, is_new_proto, tracker, &mut replies);
        }
    }
    if let Some(note) = global_note {
        h.push_global_log(note);
    }
    replies
}
