//! Live multi-threaded NSO TCP session worker with 100% byte-faithful Teamobi/NSOVTIDOL login,
//! exact -32 extended framing, -28/-101 CLIENT_OK handshake, 30Hz Class_kd physics,
//! real vData/vMap/vSkill/vItem parsing, dynamic SmallImage fetching, and ZNativeRelogin/Class_dl
//! hardened Auto-ReLogin (immediate socket teardown before cooldown, 900s/cooldown alert parser,
//! permanent-auth-error halt, 30s stage timeouts, and iOS Wi-Fi/4G silent-drop watchdog).

use std::collections::HashSet;
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use crate::bot::BotState;
use crate::gamedata::GameDataDb;
use crate::host::HostRuntime;
use crate::net::{NsoMessage, NsoTcpClient};
use crate::protocol::*;
use crate::shared::{FLAG_RECONNECT, ProtocolVersion};
use crate::world::{FloatText, LiveWorld, NpcDialogState, OtherPlayer, OutgoingAction, SessionPhase, VisualFx, ZoneEntry};

const AUTH_STAGE_TIMEOUT_SECS: u64 = 30;
const DATA_SYNC_FALLBACK_SECS: u64 = 10;
const CHAR_TO_MAP_TIMEOUT_SECS: u64 = 30;
const WATCHDOG_ACTIVE_SILENCE_SECS: u64 = 12;
const WATCHDOG_KEEPALIVE_PROBE_SECS: u64 = 28;
const WATCHDOG_KEEPALIVE_DEAD_SECS: u64 = 42;

static TOKEN_NONCE: AtomicU64 = AtomicU64::new(1);

#[derive(Default)]
struct DataSyncState {
    expected: Option<(u8, u8, u8, u8)>,
    pending_mask: u8, // bit 0=data, 1=map, 2=skill, 3=item
    sent_client_ok: bool,
    versions_received_at: Option<Instant>,
}

#[derive(Default)]
struct AssetFetchTracker {
    requested_imgs: HashSet<i32>,
    requested_mobs: HashSet<i16>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AlertReloginAction {
    None,
    /// Permanent credential/ban/version failure — never spam relogin!
    StopPermanently(String),
    /// Server asked us to wait `secs` (or account already logged in / maintenance) — close socket immediately & relogin after `secs`.
    ForceReloginAfter { secs: u64, reason: String },
}

#[derive(Default)]
struct PacketLoopSignals {
    entered_in_game: bool,
    entered_char_select: bool,
    alert_action: AlertReloginAction,
}

impl Default for AlertReloginAction {
    fn default() -> Self {
        Self::None
    }
}

pub fn make_numeric_random_token(account_id: u32) -> String {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos() as u64)
        .unwrap_or(0);
    let seq = TOKEN_NONCE.fetch_add(1, Ordering::Relaxed);
    let mut seed: u64 = (account_id as u64)
        .wrapping_mul(6364136223846793005)
        .wrapping_add(nanos ^ seq.wrapping_mul(0x9E3779B97F4A7C15))
        .wrapping_add(1442695040888963407);
    let mut out = String::with_capacity(12);
    for _ in 0..12 {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        let digit = ((seed >> 33) % 10) as u8;
        out.push((b'0' + digit) as char);
    }
    out
}

/// Exact `ZNativeRelogin.java` backoff progression: 5s -> 10s -> 15s -> 25s.
pub fn relogin_backoff_secs(fail_count: u32) -> u64 {
    match fail_count {
        0 | 1 => 5,
        2 => 10,
        3 => 15,
        _ => 25,
    }
}

fn extract_first_number(text: &str) -> Option<u64> {
    let mut val: u64 = 0;
    let mut found = false;
    for ch in text.chars() {
        if let Some(d) = ch.to_digit(10) {
            val = val.saturating_mul(10).saturating_add(d as u64);
            found = true;
        } else if found {
            break;
        }
    }
    if found { Some(val) } else { None }
}

/// Exact TeaMobi/NSOVTIDOL server alert classifier (matches `ZNativeRelogin.java` penalty/cooldown handling).
pub fn parse_server_alert_policy(alert: &str) -> AlertReloginAction {
    let low = alert.to_lowercase();

    // 1. Permanent auth / account lock / version errors -> DO NOT spam relogin!
    let is_perm_err = low.contains("không chính xác")
        || low.contains("khong chinh xac")
        || low.contains("sai mật khẩu")
        || low.contains("sai mat khau")
        || low.contains("sai tài khoản")
        || low.contains("sai tai khoan")
        || low.contains("bị khóa")
        || low.contains("bi khoa")
        || low.contains("không tồn tại")
        || low.contains("khong ton tai")
        || low.contains("chưa kích hoạt")
        || low.contains("phiên bản mới")
        || low.contains("phien ban moi")
        || low.contains("tải bản mới")
        || low.contains("wrong password")
        || low.contains("account locked");
    if is_perm_err {
        return AlertReloginAction::StopPermanently(alert.to_string());
    }

    // 2. Explicit cooldown / 900s anti-spam penalty ("Vui lòng đợi XX giây", "900s", "chờ 15 giây")
    let has_wait_hint = low.contains("đợi")
        || low.contains("doi ")
        || low.contains("chờ")
        || low.contains("cho ")
        || low.contains("quá nhanh")
        || low.contains("qua nhanh")
        || low.contains("thử lại sau")
        || low.contains("thu lai sau")
        || low.contains("900")
        || low.contains("wait");
    if has_wait_hint {
        if let Some(n) = extract_first_number(&low) {
            let is_minutes = low.contains("phút") || low.contains("phut") || low.contains("minute");
            let raw_secs = if is_minutes && n <= 30 { n * 60 } else { n };
            let secs = raw_secs.saturating_add(2).clamp(5, 960);
            let reason = if raw_secs >= 600 {
                format!("Bị phạt {}s · Chờ hết phạt rồi tự vào lại", raw_secs)
            } else {
                format!("Server yêu cầu chờ {}s", raw_secs)
            };
            return AlertReloginAction::ForceReloginAfter { secs, reason };
        }
    }

    // 3. "Tài khoản đang được đăng nhập" / kicked from another device -> close & wait 12s so server clears old session!
    let is_already_online = low.contains("đang được đăng nhập")
        || low.contains("dang duoc dang nhap")
        || low.contains("nơi khác")
        || low.contains("noi khac")
        || low.contains("thiết bị khác")
        || low.contains("đang online")
        || low.contains("already logged");
    if is_already_online {
        return AlertReloginAction::ForceReloginAfter {
            secs: 12,
            reason: "TK đang kẹt phiên cũ · Đóng socket chờ 12s rồi ReLogin".into(),
        };
    }

    // 4. Server maintenance / overload -> back off 30s cleanly
    let is_maint = low.contains("bảo trì")
        || low.contains("bao tri")
        || low.contains("quá tải")
        || low.contains("qua tai")
        || low.contains("đầy")
        || low.contains("maintenance");
    if is_maint {
        return AlertReloginAction::ForceReloginAfter {
            secs: 30,
            reason: "Server bảo trì/đầy · Chờ 30s rồi ReLogin".into(),
        };
    }

    AlertReloginAction::None
}

/// Interruptible 200ms-polled countdown sleep that publishes live countdown to `w.status_text`.
/// Returns `false` if this session generation was superseded or stopped.
fn sleep_with_countdown(
    host: &Arc<Mutex<HostRuntime>>,
    account_id: u32,
    gen_id: u64,
    total_secs: u64,
    prefix: &str,
) -> bool {
    if total_secs == 0 {
        return host.lock().map(|h| h.session_gen(account_id) == gen_id).unwrap_or(false);
    }
    let deadline = Instant::now() + Duration::from_secs(total_secs);
    let mut last_shown_sec = u64::MAX;
    loop {
        let now = Instant::now();
        if now >= deadline {
            return host.lock().map(|h| h.session_gen(account_id) == gen_id).unwrap_or(false);
        }
        let rem_secs = (deadline.saturating_duration_since(now).as_millis() as u64 + 999) / 1000;
        if rem_secs != last_shown_sec {
            last_shown_sec = rem_secs;
            if let Ok(mut h) = host.lock() {
                if h.session_gen(account_id) != gen_id {
                    return false;
                }
                if let Some(w) = h.worlds.get_mut(&account_id) {
                    w.status_text = format!("{} ({}s)...", prefix, rem_secs);
                }
            } else {
                return false;
            }
        }
        let step = deadline.saturating_duration_since(now).min(Duration::from_millis(200));
        thread::sleep(step);
        if host.lock().map(|h| h.session_gen(account_id) != gen_id).unwrap_or(true) {
            return false;
        }
    }
}

pub fn spawn_session_thread(host: Arc<Mutex<HostRuntime>>, account_id: u32, gen_id: u64) {
    spawn_session_thread_with_delay(host, account_id, gen_id, 0);
}

pub fn spawn_session_thread_with_delay(
    host: Arc<Mutex<HostRuntime>>,
    account_id: u32,
    gen_id: u64,
    initial_delay_secs: u64,
) {
    thread::spawn(move || {
        if initial_delay_secs > 0 {
            if let Ok(mut h) = host.lock() {
                if h.session_gen(account_id) != gen_id {
                    return;
                }
                if let Some(w) = h.worlds.get_mut(&account_id) {
                    w.reset_to_offline(format!("Đang ReLogin (chờ {}s)...", initial_delay_secs), SessionPhase::Connecting);
                    w.push_log(format!("[RELOGIN] Đã đóng socket cũ, chờ {}s rồi kết nối lại...", initial_delay_secs));
                }
            }
            if !sleep_with_countdown(&host, account_id, gen_id, initial_delay_secs, "ReLogin sau") {
                return;
            }
        }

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
            // Handshake timeout 12s matching Class_dl.Z_HANDSHAKE_SILENCE_MS
            let client_res = NsoTcpClient::connect_and_handshake(&srv.host, srv.port, proxy.as_ref(), 12_000);

            let mut client = match client_res {
                Ok(c) => {
                    let ping = t0.elapsed().as_millis() as i32;
                    if let Ok(mut h) = host.lock() {
                        if h.session_gen(account_id) != gen_id {
                            c.shutdown();
                            return;
                        }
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
                        reconnect_attempt = reconnect_attempt.saturating_add(1);
                        let wait_sec = relogin_backoff_secs(reconnect_attempt);
                        let prefix = format!("Lỗi kết nối · ReLogin lần {} sau", reconnect_attempt);
                        if !sleep_with_countdown(&host, account_id, gen_id, wait_sec, &prefix) {
                            return;
                        }
                        continue;
                    }
                    return;
                }
            };

            // Exact Class_hj.a() sequence: CLIENT_INFO (-29/-125) then LOGIN (-29/-127) with fresh 12-digit random token!
            let token = make_numeric_random_token(acc.id);
            let mut init_write_err: Option<String> = None;
            if let Err(e) = client.send(&build_client_info(acc.version)) {
                init_write_err = Some(format!("Gửi CLIENT_INFO lỗi: {}", e));
            } else if let Err(e) = client.send(&build_login(&acc.user, &acc.pass, acc.version, &token, srv.server_type)) {
                init_write_err = Some(format!("Gửi LOGIN lỗi: {}", e));
            }

            if let Some(err_str) = init_write_err {
                // CRITICAL: Shut down socket BEFORE sleeping so server sees TCP FIN immediately!
                client.shutdown();
                drop(client);
                let should_retry = {
                    let Ok(mut h) = host.lock() else { return };
                    if h.session_gen(account_id) != gen_id { return; }
                    h.set_world_error(account_id, err_str.clone());
                    h.accounts.iter().find(|a| a.id == account_id).map(|a| a.config.has(FLAG_RECONNECT)).unwrap_or(false)
                };
                if should_retry {
                    reconnect_attempt = reconnect_attempt.saturating_add(1);
                    let wait_sec = relogin_backoff_secs(reconnect_attempt);
                    if !sleep_with_countdown(&host, account_id, gen_id, wait_sec, "Gửi Login lỗi · ReLogin sau") {
                        return;
                    }
                    continue;
                }
                return;
            }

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
            let auth_started_at = Instant::now();
            let mut char_select_at: Option<Instant> = None;
            let mut in_game = false;

            // Exact Class_dl.java iOS silent network-drop watchdog trackers!
            let mut last_recv_at = Instant::now();
            let mut unacked_sends: u32 = 0;
            let mut unacked_since: Option<Instant> = None;
            let mut keepalive_probe_sent = false;

            let mut disconnect_requested = false;
            let mut conn_lost_msg: Option<String> = None;
            let mut forced_cooldown_secs: Option<u64> = None;
            let mut permanent_stop = false;

            loop {
                let pending_actions: Vec<OutgoingAction> = {
                    let Ok(mut h) = host.lock() else { return };
                    if h.session_gen(account_id) != gen_id {
                        client.shutdown();
                        return;
                    }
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

                    // 10Hz real 15-module NSOVTIDOL BotRunner + cross-account Party teammates + visual decay
                    if last_bot_tick.elapsed() >= Duration::from_millis(100) {
                        last_bot_tick = Instant::now();
                        let my_group = h.accounts.iter().find(|a| a.id == account_id).map(|a| a.group_name.clone()).unwrap_or_default();
                        let my_srv = h.accounts.iter().find(|a| a.id == account_id).map(|a| a.server_id).unwrap_or(0);
                        let teammates: Vec<String> = if !my_group.is_empty() {
                            h.accounts.iter()
                                .filter(|a| a.id != account_id && a.server_id == my_srv && a.group_name.eq_ignore_ascii_case(&my_group))
                                .filter_map(|a| h.worlds.get(&a.id).filter(|w| w.phase == SessionPhase::InGame && !w.char_name.is_empty()).map(|w| w.char_name.clone()))
                                .collect()
                        } else {
                            Vec::new()
                        };
                        let host_ref = &mut *h;
                        let db = &host_ref.gamedata;
                        if let Some(w) = host_ref.worlds.get_mut(&account_id) {
                            w.decay_visuals();
                            if auto_on && w.phase == SessionPhase::InGame {
                                bot.step(w, &cfg, &map, db, &teammates, &mut out);
                            }
                        }
                    }
                    out
                };

                // Helper closure for checked sends (never swallow BrokenPipe/ConnectionReset!)
                macro_rules! send_checked {
                    ($msg:expr) => {{
                        if let Err(e) = client.send($msg) {
                            conn_lost_msg = Some(format!("Mất kết nối khi gửi gói tin: {}", e));
                            break;
                        }
                        if in_game {
                            unacked_sends = unacked_sends.saturating_add(1);
                            if unacked_since.is_none() {
                                unacked_since = Some(Instant::now());
                            }
                        }
                    }};
                }

                for act in pending_actions {
                    match act {
                        OutgoingAction::Disconnect => {
                            disconnect_requested = true;
                            break;
                        }
                        OutgoingAction::SelectChar(name) => {
                            send_checked!(&build_select_char(&name));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    w.packets_tx += 1;
                                    w.status_text = format!("Đang vào nhân vật {}...", name);
                                    w.push_log(format!("[TX] Chọn nhân vật '{}'", name));
                                }
                            }
                        }
                        OutgoingAction::MoveTo(x, y) => {
                            send_checked!(&build_move(x, y));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_tx += 1; }
                            }
                        }
                        OutgoingAction::AttackMobs(mobs) => {
                            if !mobs.is_empty() {
                                send_checked!(&build_attack_mobs(&mobs));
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
                        OutgoingAction::SelectSkill(sid) => { send_checked!(&build_select_skill(sid)); }
                        OutgoingAction::UseSkillSelf(sid) => {
                            send_checked!(&build_use_skill_self(sid));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    w.packets_tx += 1;
                                    let (px, py, dir) = (w.body.x, w.body.y, w.body.dir);
                                    w.effects.push(VisualFx { kind: 4, eff_id: 0, x: px, y: py - 24, dir, age: 0, life: 12 });
                                }
                            }
                        }
                        OutgoingAction::PickItem(iid) => { send_checked!(&build_pick_item(iid)); }
                        OutgoingAction::UseBagItem(idx) => { send_checked!(&build_use_item(idx)); }
                        OutgoingAction::ChangeZone(z) => { send_checked!(&build_change_zone(z, -1)); }
                        OutgoingAction::RequestZones => { send_checked!(&build_request_zones()); }
                        OutgoingAction::EnterWaypoint => { send_checked!(&build_enter_waypoint()); }
                        OutgoingAction::OpenNpc(nid) => { send_checked!(&build_open_npc(nid)); }
                        OutgoingAction::NpcMenuChoice(nid, m, s) => { send_checked!(&build_npc_menu_choice(nid, m, s)); }
                        OutgoingAction::Revive(to_town) => {
                            if to_town { send_checked!(&build_revive_town()); }
                            else { send_checked!(&build_revive_here()); }
                        }
                        OutgoingAction::ChatMap(txt) => {
                            send_checked!(&build_chat_map(&txt));
                            if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    let cname = w.char_name.clone();
                                    w.push_chat(format!("{}: {}", cname, txt));
                                }
                            }
                        }
                        OutgoingAction::PartyInvite(name) => { send_checked!(&build_party_invite(&name)); }
                        OutgoingAction::PartyAccept(cid) => { send_checked!(&build_party_accept(cid)); }
                    }
                }

                if disconnect_requested {
                    client.shutdown();
                    drop(client);
                    if let Ok(mut h) = host.lock() {
                        if let Some(w) = h.worlds.get_mut(&account_id) {
                            w.reset_to_offline("Đã ngắt kết nối".into(), SessionPhase::Offline);
                        }
                    }
                    return;
                }

                // Read incoming packets (only if send loop didn't already fail)
                let mut read_any = false;
                if conn_lost_msg.is_none() {
                    for _ in 0..32 {
                        match client.try_recv() {
                            Ok(Some(msg)) => {
                                read_any = true;
                                last_recv_at = Instant::now();
                                unacked_sends = 0;
                                unacked_since = None;
                                keepalive_probe_sent = false;

                                let mut sig = PacketLoopSignals::default();
                                let followups = handle_incoming_packet(
                                    &host, account_id, acc.version, &acc.char_name, &data_root,
                                    &mut sync_state, &mut asset_tracker, &mut sig, msg.cmd, &msg.payload,
                                );

                                if sig.entered_char_select && char_select_at.is_none() {
                                    char_select_at = Some(Instant::now());
                                }
                                if sig.entered_in_game {
                                    in_game = true;
                                    // ONLY reset reconnect backoff once actually IN_GAME!
                                    reconnect_attempt = 0;
                                }

                                for fmsg in followups {
                                    if let Err(e) = client.send(&fmsg) {
                                        conn_lost_msg = Some(format!("Mất kết nối khi phản hồi gói tin: {}", e));
                                        break;
                                    }
                                    if let Ok(mut h) = host.lock() {
                                        if let Some(w) = h.worlds.get_mut(&account_id) { w.packets_tx += 1; }
                                    }
                                }
                                if conn_lost_msg.is_some() {
                                    break;
                                }

                                match sig.alert_action {
                                    AlertReloginAction::None => {}
                                    AlertReloginAction::StopPermanently(reason) => {
                                        permanent_stop = true;
                                        conn_lost_msg = Some(reason);
                                        break;
                                    }
                                    AlertReloginAction::ForceReloginAfter { secs, reason } => {
                                        forced_cooldown_secs = Some(secs);
                                        conn_lost_msg = Some(reason);
                                        break;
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
                }

                // Stage timeouts & iOS silent-drop watchdog (exact ZNativeRelogin + Class_dl!)
                if conn_lost_msg.is_none() {
                    if !in_game {
                        // Data sync fallback: if SUB_DATA_VERSIONS arrived >10s ago and CLIENT_OK wasn't sent yet, force it!
                        if !sync_state.sent_client_ok {
                            if let Some(vt) = sync_state.versions_received_at {
                                if vt.elapsed() >= Duration::from_secs(DATA_SYNC_FALLBACK_SECS) {
                                    sync_state.sent_client_ok = true;
                                    if let Err(e) = client.send(&build_client_ok()) {
                                        conn_lost_msg = Some(format!("CLIENT_OK fallback lỗi: {}", e));
                                    } else if let Ok(mut h) = host.lock() {
                                        if let Some(w) = h.worlds.get_mut(&account_id) {
                                            w.packets_tx += 1;
                                            w.push_log("[RELOGIN] Fallback gửi CLIENT_OK (-28/-101) sau 10s chờ đồng bộ".into());
                                        }
                                    }
                                }
                            }
                        }

                        if conn_lost_msg.is_none() {
                            if let Some(cs_at) = char_select_at {
                                if cs_at.elapsed() >= Duration::from_secs(CHAR_TO_MAP_TIMEOUT_SECS) {
                                    conn_lost_msg = Some("Quá thời gian chờ vào Map (30s) · Tự ReLogin".into());
                                }
                            } else if auth_started_at.elapsed() >= Duration::from_secs(AUTH_STAGE_TIMEOUT_SECS) {
                                conn_lost_msg = Some("Quá thời gian chờ đăng nhập (30s) · Tự ReLogin".into());
                            }
                        }
                    } else {
                        // In-game silent network-drop detection (Wi-Fi <-> 4G blackhole on iOS)
                        let recv_silence = last_recv_at.elapsed();
                        let unacked_elapsed = unacked_since.map(|t| t.elapsed()).unwrap_or(Duration::ZERO);
                        if unacked_sends >= 2
                            && recv_silence >= Duration::from_secs(WATCHDOG_ACTIVE_SILENCE_SECS)
                            && unacked_elapsed >= Duration::from_secs(WATCHDOG_ACTIVE_SILENCE_SECS)
                        {
                            conn_lost_msg = Some("Phát hiện đứt mạng ngầm (NET_SILENCE 12s) · Tự ReLogin".into());
                        } else if recv_silence >= Duration::from_secs(WATCHDOG_KEEPALIVE_DEAD_SECS) {
                            conn_lost_msg = Some("Server im lặng quá 42s (KEEPALIVE_TIMEOUT) · Tự ReLogin".into());
                        } else if recv_silence >= Duration::from_secs(WATCHDOG_KEEPALIVE_PROBE_SECS) && !keepalive_probe_sent {
                            keepalive_probe_sent = true;
                            if let Err(e) = client.send(&build_request_zones()) {
                                conn_lost_msg = Some(format!("Keepalive probe lỗi: {}", e));
                            } else if let Ok(mut h) = host.lock() {
                                if let Some(w) = h.worlds.get_mut(&account_id) {
                                    w.packets_tx += 1;
                                }
                            }
                        }
                    }
                }

                if let Some(err_str) = conn_lost_msg {
                    // CRITICAL RELOGIN FIX: ALWAYS tear down old TCP socket BEFORE sleeping so TeaMobi receives FIN immediately!
                    client.shutdown();
                    drop(client);

                    let should_retry = {
                        let Ok(mut h) = host.lock() else { return };
                        if h.session_gen(account_id) != gen_id { return; }
                        if let Some(w) = h.worlds.get_mut(&account_id) {
                            w.reset_to_offline(err_str.clone(), SessionPhase::Error);
                            w.push_log(format!("[RELOGIN] {}", err_str));
                        }
                        h.push_global_log(format!("[#{} {}] {}", acc.id, acc.user, err_str));
                        if permanent_stop {
                            false
                        } else {
                            h.accounts.iter().find(|a| a.id == account_id).map(|a| a.config.has(FLAG_RECONNECT)).unwrap_or(false)
                        }
                    };

                    if should_retry {
                        reconnect_attempt = reconnect_attempt.saturating_add(1);
                        let backoff = relogin_backoff_secs(reconnect_attempt);
                        let wait_sec = forced_cooldown_secs.map(|s| s.max(backoff)).unwrap_or(backoff);
                        let prefix = if wait_sec >= 600 {
                            "Bị phạt 900s · ReLogin sau".to_string()
                        } else {
                            format!("ReLogin lần {} sau", reconnect_attempt)
                        };
                        if let Ok(mut h) = host.lock() {
                            if let Some(w) = h.worlds.get_mut(&account_id) {
                                w.push_log(format!("[RELOGIN] Đã ngắt socket sạch · chờ {}s rồi đăng nhập lại (lần {})", wait_sec, reconnect_attempt));
                            }
                        }
                        if !sleep_with_countdown(&host, account_id, gen_id, wait_sec, &prefix) {
                            return;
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
    sig: &mut PacketLoopSignals,
    cmd: i8,
    payload: &[u8],
) -> Vec<NsoMessage> {
    let mut replies = Vec::new();
    let Ok(mut h) = host.lock() else { return replies };
    let mut global_note: Option<String> = None;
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
                sync.versions_received_at = Some(Instant::now());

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
                            sig.entered_char_select = true;
                            if chars.is_empty() {
                                w.status_text = "Tài khoản chưa tạo nhân vật trên Server này".into();
                                w.push_log("[CHAR] Danh sách nhân vật trống (0 NV)".into());
                                sig.alert_action = AlertReloginAction::StopPermanently(
                                    "Tài khoản chưa tạo nhân vật trên Server này".into(),
                                );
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
                    sig.entered_in_game = true;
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
                    sig.alert_action = parse_server_alert_policy(&alert);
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
                        sig.alert_action = parse_server_alert_policy(&txt);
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_relogin_alert_policy_cooldowns_and_perm_errors() {
        assert_eq!(
            parse_server_alert_policy("Vui lòng đợi 15 giây để đăng nhập lại."),
            AlertReloginAction::ForceReloginAfter {
                secs: 17,
                reason: "Server yêu cầu chờ 15s".into(),
            }
        );
        match parse_server_alert_policy("Bạn đăng nhập quá nhanh, vui lòng chờ 900 giây!") {
            AlertReloginAction::ForceReloginAfter { secs, .. } => assert_eq!(secs, 902),
            other => panic!("Expected 900s penalty cooldown, got {:?}", other),
        }
        match parse_server_alert_policy("Tài khoản đang được đăng nhập tại thiết bị khác") {
            AlertReloginAction::ForceReloginAfter { secs, .. } => assert_eq!(secs, 12),
            other => panic!("Expected 12s already-logged-in cooldown, got {:?}", other),
        }
        match parse_server_alert_policy("Tài khoản hoặc mật khẩu không chính xác!") {
            AlertReloginAction::StopPermanently(_) => {}
            other => panic!("Expected StopPermanently on wrong password, got {:?}", other),
        }
        assert_eq!(parse_server_alert_policy("Chào mừng bạn đến với Ninja School"), AlertReloginAction::None);
    }

    #[test]
    fn test_relogin_backoff_and_fresh_tokens() {
        assert_eq!(relogin_backoff_secs(1), 5);
        assert_eq!(relogin_backoff_secs(2), 10);
        assert_eq!(relogin_backoff_secs(3), 15);
        assert_eq!(relogin_backoff_secs(4), 25);
        assert_eq!(relogin_backoff_secs(9), 25);

        let t1 = make_numeric_random_token(1);
        let t2 = make_numeric_random_token(1);
        assert_eq!(t1.len(), 12);
        assert_eq!(t2.len(), 12);
        assert!(t1.chars().all(|c| c.is_ascii_digit()));
        assert_ne!(t1, t2);
    }
}
