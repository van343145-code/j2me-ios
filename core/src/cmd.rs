//! Ultra-lightweight pure-Rust CMD engine for iOS QLTK (zero external deps, microsecond execution).
//! Drives multi-account headless control, NSOVTIDOL ReLogin, zone/chat/auto/HP/MP/map tuning,
//! server/log inspection, and UI directives (`view:<id>`, `hide`) straight from a single command line.

use std::sync::{Arc, Mutex};

use crate::host::HostRuntime;
use crate::nav::find_map_path;
use crate::shared::{
    json_escape, ProtocolVersion, FLAG_BUFF, FLAG_CAVE, FLAG_CLONE, FLAG_ELITE, FLAG_GOBACK,
    FLAG_LOOT, FLAG_PARTY, FLAG_RECONNECT, FLAG_TANSAT,
};
use crate::world::OutgoingAction;

#[derive(Debug, Clone)]
pub struct CmdResult {
    pub output: String,
    pub ui_action: String, // "", "hide", "view:<id>", "clear"
}

impl CmdResult {
    fn text(s: impl Into<String>) -> Self {
        Self { output: s.into(), ui_action: String::new() }
    }
    fn with_ui(s: impl Into<String>, ui: impl Into<String>) -> Self {
        Self { output: s.into(), ui_action: ui.into() }
    }
    pub fn to_json(&self) -> String {
        format!(
            "{{\"out\":\"{}\",\"ui\":\"{}\"}}",
            json_escape(&self.output),
            json_escape(&self.ui_action)
        )
    }
}

fn resolve_target_ids(h: &HostRuntime, selector: &str) -> Vec<u32> {
    let sel = selector.trim().to_lowercase();
    if sel == "all" || sel == "*" {
        return h.accounts.iter().map(|a| a.id).collect();
    }
    if sel == "sel" || sel == "selected" {
        return h.accounts.iter().filter(|a| a.selected).map(|a| a.id).collect();
    }
    if let Ok(id) = sel.parse::<u32>() {
        if h.accounts.iter().any(|a| a.id == id) {
            return vec![id];
        }
    }
    // Also allow matching by username or char name!
    h.accounts
        .iter()
        .filter(|a| a.user.eq_ignore_ascii_case(&sel) || a.char_name.eq_ignore_ascii_case(&sel))
        .map(|a| a.id)
        .collect()
}

pub fn execute_cmd(shared: &Arc<Mutex<HostRuntime>>, raw_line: &str) -> CmdResult {
    let trimmed = raw_line.trim();
    if trimmed.is_empty() {
        return CmdResult::text("Nhập 'help' để xem danh sách lệnh CMD Rust.");
    }
    let parts: Vec<&str> = trimmed.split_whitespace().collect();
    let op = parts[0].to_lowercase();

    match op.as_str() {
        "help" | "?" => CmdResult::text(
            "=== NSOVTIDOL RUST CMD v3.0 (100% Pure Rust · 0 FPS) ===\n\
             st                      : Xem trạng thái toàn bộ nick\n\
             sv                      : Danh sách Server & ID\n\
             start/stop/rl <id|all>  : Bật / Dừng / ReLogin sạch\n\
             auto <id|all> <on|off>  : Bật / Tắt toàn bộ Auto\n\
             ts/ta/gb/pt/buff/loot/clone/cave <id|all> <on|off> : Bật/tắt từng Auto\n\
             reconn <id|all> <on|off>: Bật / Tắt Auto ReLogin\n\
             go <id|all> <map> [khu] : Tự chạy BFS sang map đích + đổi khu\n\
             zone <id|all> <khu> (k) : Đổi khu tức thì (0..29)\n\
             chat <id|all> <nội dung>: Gửi chat map\n\
             hp/mp <id|all> <%>      : Chỉnh % bơm HP / MP\n\
             add <user> <pass> [svId] [ver] [char] : Thêm nick mới\n\
             del <id> | log [id]     : Xóa nick / Xem log socket\n\
             view <id> | 0fps | clear: Xem game Rust / Ẩn 0 FPS / Xóa"
        ),

        "clear" | "cls" => CmdResult::with_ui("Đã xóa khung CMD.", "clear"),

        "hide" | "0fps" => CmdResult::with_ui("Chuyển sang chế độ Tối OLED · 0 FPS GPU (Rust TCP vẫn chạy ngầm 100%).", "hide"),

        "view" => {
            let Some(sel) = parts.get(1) else {
                return CmdResult::text("Cú pháp: view <id|user>");
            };
            let target = {
                let Ok(h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
                resolve_target_ids(&h, sel).into_iter().next()
            };
            match target {
                Some(id) => CmdResult::with_ui(format!("Đang mở cửa sổ xem game 4x HD cho nick #{}...", id), format!("view:{}", id)),
                None => CmdResult::text(format!("Không tìm thấy nick '{}'. Gõ 'st' để xem ID.", sel)),
            }
        }

        "st" | "status" => {
            let Ok(h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            if h.accounts.is_empty() {
                return CmdResult::text("Chưa có tài khoản nào. Gõ: add <user> <pass> [svId] [251|217|188]");
            }
            let mut out = format!("=== TRẠNG THÁI QLTK ({} nick · {} Map thật) ===\n", h.accounts.len(), h.maps.len());
            for a in &h.accounts {
                let sv_name = h.servers.iter().find(|s| s.id == a.server_id).map(|s| s.name.as_str()).unwrap_or("?");
                let w = h.worlds.get(&a.id);
                let phase = w.map(|x| x.phase.as_str()).unwrap_or("OFFLINE");
                let cname = w.map(|x| x.char_name.as_str()).filter(|s| !s.is_empty()).unwrap_or(a.user.as_str());
                let auto_s = if a.auto_enabled { "AUTO" } else { "TAY" };
                let rc_s = if a.config.has(FLAG_RECONNECT) { "RL:ON" } else { "RL:OFF" };
                if let Some(w) = w {
                    if phase == "IN_GAME" {
                        out.push_str(&format!(
                            "#{} {} [{}] Lv.{} | {} K{} | HP {}/{} MP {}/{} | {}ms | {} {}\n",
                            a.id, cname, sv_name, w.level, w.map_name, w.zone_id,
                            w.hp, w.max_hp, w.mp, w.max_mp, w.ping_ms, auto_s, rc_s
                        ));
                    } else {
                        out.push_str(&format!(
                            "#{} {} [{} v{}] | {} | {} | {} {}\n",
                            a.id, a.user, sv_name, a.version.short_code(), phase, w.status_text, auto_s, rc_s
                        ));
                    }
                } else {
                    out.push_str(&format!("#{} {} [{}] | OFFLINE\n", a.id, a.user, sv_name));
                }
            }
            CmdResult::text(out.trim_end())
        }

        "sv" | "servers" => {
            let Ok(h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let mut out = String::from("=== DANH SÁCH MÁY CHỦ NSO ===\n");
            for s in &h.servers {
                out.push_str(&format!("  [{}] {} -> {}:{} (type={})\n", s.id, s.name, s.host, s.port, s.server_type));
            }
            CmdResult::text(out.trim_end())
        }

        "start" => {
            let sel = parts.get(1).copied().unwrap_or("all");
            let ids = {
                let Ok(h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
                resolve_target_ids(&h, sel)
            };
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                HostRuntime::start_account(shared, id);
            }
            CmdResult::text(format!("Đã khởi chạy {} nick ở chế độ Rust 0 FPS ({:?}).", ids.len(), ids))
        }

        "stop" => {
            let sel = parts.get(1).copied().unwrap_or("all");
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                h.stop_account(id);
            }
            CmdResult::text(format!("Đã dừng {} nick ({:?}).", ids.len(), ids))
        }

        "relogin" | "rl" => {
            let sel = parts.get(1).copied().unwrap_or("all");
            let ids = {
                let Ok(h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
                resolve_target_ids(&h, sel)
            };
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                HostRuntime::relogin_account(shared, id);
            }
            CmdResult::text(format!("Đã kích hoạt ReLogin sạch (ngắt socket -> chờ 2s -> vào lại) cho {} nick ({:?}).", ids.len(), ids))
        }

        "auto" => {
            let (Some(sel), Some(flag)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text("Cú pháp: auto <id|all> <on|off>");
            };
            let turn_on = matches!(flag.to_lowercase().as_str(), "on" | "1" | "bat" | "true");
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    a.auto_enabled = turn_on;
                }
            }
            h.persistence.save_accounts(&h.accounts);
            CmdResult::text(format!("Đã {} Auto cho {} nick.", if turn_on { "BẬT" } else { "TẮT" }, ids.len()))
        }

        "ts" | "ta" | "gb" | "pt" | "buff" | "loot" | "clone" | "cave" => {
            let (Some(sel), Some(flag)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text(format!("Cú pháp: {} <id|all> <on|off>", op));
            };
            let turn_on = matches!(flag.to_lowercase().as_str(), "on" | "1" | "bat" | "true");
            let (bit, label) = match op.as_str() {
                "ts" => (FLAG_TANSAT, "Tàn sát"),
                "ta" => (FLAG_ELITE, "Săn Tinh Anh/Thủ Lĩnh"),
                "gb" => (FLAG_GOBACK, "Goback BFS"),
                "pt" => (FLAG_PARTY, "Auto PT nhóm"),
                "buff" => (FLAG_BUFF, "Quạt Buff"),
                "loot" => (FLAG_LOOT, "Nhặt đồ"),
                "clone" => (FLAG_CLONE, "Phân thân"),
                _ => (FLAG_CAVE, "Hang động"),
            };
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    if turn_on {
                        a.config.flags |= bit;
                        a.auto_enabled = true;
                    } else {
                        a.config.flags &= !bit;
                    }
                }
            }
            h.persistence.save_accounts(&h.accounts);
            CmdResult::text(format!("Đã {} Auto [{}] cho {} nick.", if turn_on { "BẬT" } else { "TẮT" }, label, ids.len()))
        }

        "go" => {
            let (Some(sel), Some(m_str)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text("Cú pháp: go <id|all> <mapId> [khu]");
            };
            let Ok(mid) = m_str.parse::<u16>() else {
                return CmdResult::text("Map ID không hợp lệ.");
            };
            let zone_opt = parts.get(3).and_then(|s| s.parse::<u8>().ok()).map(|z| z.min(29));
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            let mut preview_route = String::new();
            for &id in &ids {
                let cur_map = h.worlds.get(&id).map(|w| w.map_id).unwrap_or(10);
                let path = find_map_path(cur_map, mid);
                if preview_route.is_empty() {
                    preview_route = path.iter().map(|x| x.to_string()).collect::<Vec<_>>().join(" -> ");
                }
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    a.config.map_id = mid;
                    a.config.flags |= FLAG_GOBACK;
                    a.auto_enabled = true;
                    if let Some(z) = zone_opt {
                        a.config.zone_id = z;
                    }
                }
            }
            h.persistence.save_accounts(&h.accounts);
            let z_txt = zone_opt.map(|z| format!(" · Khu {}", z)).unwrap_or_default();
            CmdResult::text(format!("Bật tự chạy BFS sang Map {}{} ({} nick). Lộ trình: {}", mid, z_txt, ids.len(), preview_route))
        }

        "reconn" | "autorelogin" => {
            let (Some(sel), Some(flag)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text("Cú pháp: reconn <id|all> <on|off>");
            };
            let turn_on = matches!(flag.to_lowercase().as_str(), "on" | "1" | "bat" | "true");
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    if turn_on { a.config.flags |= FLAG_RECONNECT; } else { a.config.flags &= !FLAG_RECONNECT; }
                }
            }
            h.persistence.save_accounts(&h.accounts);
            CmdResult::text(format!("Đã {} Auto-ReLogin cho {} nick.", if turn_on { "BẬT" } else { "TẮT" }, ids.len()))
        }

        "zone" | "k" => {
            let (Some(sel), Some(z_str)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text("Cú pháp: zone <id|all> <0..29>");
            };
            let Ok(zone_id) = z_str.parse::<u8>() else {
                return CmdResult::text("Số khu không hợp lệ (nhập 0..29).");
            };
            let zone_id = zone_id.min(29);
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    a.config.zone_id = zone_id;
                }
                h.queue_action(id, OutgoingAction::ChangeZone(zone_id));
            }
            h.persistence.save_accounts(&h.accounts);
            CmdResult::text(format!("Đã gửi lệnh đổi sang Khu {} cho {} nick.", zone_id, ids.len()))
        }

        "chat" => {
            if parts.len() < 3 {
                return CmdResult::text("Cú pháp: chat <id|all> <nội dung chat>");
            }
            let sel = parts[1];
            let msg = parts[2..].join(" ");
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                h.queue_action(id, OutgoingAction::ChatMap(msg.clone()));
            }
            CmdResult::text(format!("Đã gửi chat '{}' từ {} nick.", msg, ids.len()))
        }

        "hp" | "mp" => {
            let (Some(sel), Some(pct_s)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text(format!("Cú pháp: {} <id|all> <5..95>", op));
            };
            let Ok(pct) = pct_s.parse::<u8>() else {
                return CmdResult::text("Giá trị % không hợp lệ (5..95).");
            };
            let pct = pct.clamp(5, 95);
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    if op == "hp" { a.config.hp_min = pct; } else { a.config.mp_min = pct; }
                }
            }
            h.persistence.save_accounts(&h.accounts);
            CmdResult::text(format!("Đã đặt ngưỡng bơm {} = {}% cho {} nick.", op.to_uppercase(), pct, ids.len()))
        }

        "map" => {
            let (Some(sel), Some(m_str)) = (parts.get(1), parts.get(2)) else {
                return CmdResult::text("Cú pháp: map <id|all> <mapId>");
            };
            let Ok(mid) = m_str.parse::<u16>() else {
                return CmdResult::text("Map ID không hợp lệ.");
            };
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                if let Some(a) = h.accounts.iter_mut().find(|x| x.id == id) {
                    a.config.map_id = mid;
                }
            }
            h.persistence.save_accounts(&h.accounts);
            CmdResult::text(format!("Đã đặt Map mục tiêu = {} cho {} nick.", mid, ids.len()))
        }

        "add" => {
            if parts.len() < 3 {
                return CmdResult::text("Cú pháp: add <user> <pass> [svId=8(Kunai)] [ver=251|217|188] [char]");
            }
            let user = parts[1].to_string();
            let pass = parts[2].to_string();
            let sv_id = parts.get(3).and_then(|s| s.parse::<u32>().ok()).unwrap_or(8);
            let ver = parts.get(4).map(|s| ProtocolVersion::from_str_code(s)).unwrap_or(ProtocolVersion::V251);
            let char_name = parts.get(5).copied().unwrap_or("").to_string();
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let id = h.add_account(user.clone(), pass, char_name, sv_id, ver, 0, String::new());
            let sv_name = h.servers.iter().find(|s| s.id == sv_id).map(|s| s.name.as_str()).unwrap_or("?");
            CmdResult::text(format!("Đã thêm nick #{} '{}' -> {} (v{}). Gõ 'start {}' để vào game.", id, user, sv_name, ver.short_code(), id))
        }

        "del" | "rm" => {
            let Some(sel) = parts.get(1) else {
                return CmdResult::text("Cú pháp: del <id>");
            };
            let Ok(mut h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            let ids = resolve_target_ids(&h, sel);
            if ids.is_empty() {
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            for &id in &ids {
                h.delete_account(id);
            }
            CmdResult::text(format!("Đã xóa {} nick ({:?}).", ids.len(), ids))
        }

        "log" | "logs" => {
            let Ok(h) = shared.lock() else { return CmdResult::text("Lỗi khóa Host"); };
            if let Some(sel) = parts.get(1) {
                if let Some(id) = resolve_target_ids(&h, sel).into_iter().next() {
                    if let Some(w) = h.worlds.get(&id) {
                        if w.session_logs.is_empty() {
                            return CmdResult::text(format!("Nick #{} chưa có log.", id));
                        }
                        let start = w.session_logs.len().saturating_sub(18);
                        let lines: Vec<&str> = w.session_logs.iter().skip(start).map(|s| s.as_str()).collect();
                        return CmdResult::text(format!("=== LOG NICK #{} ===\n{}", id, lines.join("\n")));
                    }
                }
                return CmdResult::text(format!("Không tìm thấy nick '{}'.", sel));
            }
            let start = h.global_logs.len().saturating_sub(18);
            let lines: Vec<&str> = h.global_logs.iter().skip(start).map(|s| s.as_str()).collect();
            CmdResult::text(format!("=== LOG HỆ THỐNG ===\n{}", lines.join("\n")))
        }

        _ => CmdResult::text(format!("Không hiểu lệnh '{}'. Gõ 'help' để xem các lệnh hỗ trợ.", op)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn test_rust_cmd_workflow_add_tune_status_delete() {
        let tmp = std::env::temp_dir().join(format!("nso_cmd_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        let rt = Arc::new(Mutex::new(HostRuntime::new(&tmp, &tmp)));

        let r_add = execute_cmd(&rt, "add ninja_test pass123 8 251");
        assert!(r_add.output.contains("Đã thêm nick #1"));

        let r_hp = execute_cmd(&rt, "hp 1 80");
        assert!(r_hp.output.contains("80%"));

        let r_auto = execute_cmd(&rt, "auto all off");
        assert!(r_auto.output.contains("TẮT Auto"));

        let r_st = execute_cmd(&rt, "st");
        assert!(r_st.output.contains("ninja_test"));
        assert!(r_st.output.contains("Kunai"));

        let r_view = execute_cmd(&rt, "view 1");
        assert_eq!(r_view.ui_action, "view:1");

        let r_hide = execute_cmd(&rt, "0fps");
        assert_eq!(r_hide.ui_action, "hide");

        let r_del = execute_cmd(&rt, "del 1");
        assert!(r_del.output.contains("Đã xóa 1 nick"));

        let _ = std::fs::remove_dir_all(&tmp);
        let _ = PathBuf::from(".");
    }
}
