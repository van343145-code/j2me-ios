//! C FFI surface exposing HostRuntime + Viewer Bridge to the native iOS app (libnso_core.a).

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};

use crate::host::HostRuntime;
use crate::shared::{GameplayConfig, ProtocolVersion, ProxyKind};
use crate::world::OutgoingAction;

static HOST_SINGLETON: OnceLock<Arc<Mutex<HostRuntime>>> = OnceLock::new();

fn host() -> Arc<Mutex<HostRuntime>> {
    HOST_SINGLETON
        .get_or_init(|| {
            Arc::new(Mutex::new(HostRuntime::new(
                &PathBuf::from("."),
                &PathBuf::from("."),
            )))
        })
        .clone()
}

fn cstr(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

fn to_cptr(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn nso_host_init(assets_dir: *const c_char, data_dir: *const c_char) {
    let ad = PathBuf::from(cstr(assets_dir));
    let dd = PathBuf::from(cstr(data_dir));
    let _ = HOST_SINGLETON.get_or_init(|| Arc::new(Mutex::new(HostRuntime::new(&ad, &dd))));
}

#[no_mangle]
pub extern "C" fn nso_host_state_json() -> *mut c_char {
    let json = host().lock().map(|h| h.host_state_json()).unwrap_or_else(|_| "{}".into());
    to_cptr(json)
}

#[no_mangle]
pub extern "C" fn nso_viewer_scene_json() -> *mut c_char {
    let json = host().lock().map(|h| h.viewer_scene_json()).unwrap_or_else(|_| "null".into());
    to_cptr(json)
}

// ======================= ACCOUNTS =======================

#[no_mangle]
pub extern "C" fn nso_account_add(
    user: *const c_char,
    pass: *const c_char,
    char_name: *const c_char,
    server_id: u32,
    version_idx: u8,
    proxy_id: u32,
    group_name: *const c_char,
    start_now: bool,
) -> u32 {
    let shared = host();
    let id = shared
        .lock()
        .map(|mut h| {
            h.add_account(
                cstr(user),
                cstr(pass),
                cstr(char_name),
                server_id,
                ProtocolVersion::from_index(version_idx),
                proxy_id,
                cstr(group_name),
            )
        })
        .unwrap_or(0);
    if start_now && id > 0 {
        HostRuntime::start_account(&shared, id);
    }
    id
}

#[no_mangle]
pub extern "C" fn nso_account_update(
    id: u32,
    user: *const c_char,
    pass: *const c_char,
    char_name: *const c_char,
    server_id: u32,
    version_idx: u8,
    proxy_id: u32,
    group_name: *const c_char,
) {
    if let Ok(mut h) = host().lock() {
        h.update_account(
            id,
            cstr(user),
            cstr(pass),
            cstr(char_name),
            server_id,
            ProtocolVersion::from_index(version_idx),
            proxy_id,
            cstr(group_name),
        );
    }
}

#[no_mangle]
pub extern "C" fn nso_account_delete(id: u32) {
    if let Ok(mut h) = host().lock() { h.delete_account(id); }
}

#[no_mangle]
pub extern "C" fn nso_account_bulk_import(
    raw_lines: *const c_char,
    default_server_id: u32,
    default_version_idx: u8,
) -> u32 {
    host()
        .lock()
        .map(|mut h| h.bulk_import_accounts(&cstr(raw_lines), default_server_id, ProtocolVersion::from_index(default_version_idx)))
        .unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn nso_account_start(id: u32) {
    HostRuntime::start_account(&host(), id);
}

#[no_mangle]
pub extern "C" fn nso_account_stop(id: u32) {
    if let Ok(mut h) = host().lock() { h.stop_account(id); }
}

#[no_mangle]
pub extern "C" fn nso_account_relogin(id: u32) {
    HostRuntime::relogin_account(&host(), id);
}

#[no_mangle]
pub extern "C" fn nso_accounts_relogin_selected() -> u32 {
    let shared = host();
    let ids: Vec<u32> = shared
        .lock()
        .map(|h| h.accounts.iter().filter(|a| a.selected).map(|a| a.id).collect())
        .unwrap_or_default();
    let n = ids.len() as u32;
    for id in ids {
        HostRuntime::relogin_account(&shared, id);
    }
    n
}

#[no_mangle]
pub extern "C" fn nso_cmd_exec(cmd_line: *const c_char) -> *mut c_char {
    let res = crate::cmd::execute_cmd(&host(), &cstr(cmd_line));
    to_cptr(res.to_json())
}

#[no_mangle]
pub extern "C" fn nso_account_toggle_auto(id: u32) {
    if let Ok(mut h) = host().lock() { h.toggle_auto(id); }
}

#[no_mangle]
pub extern "C" fn nso_account_set_select(id: u32, selected: bool) {
    if let Ok(mut h) = host().lock() { h.set_select(id, selected); }
}

#[no_mangle]
pub extern "C" fn nso_accounts_select_all(selected: bool) {
    if let Ok(mut h) = host().lock() { h.select_all(selected); }
}

#[no_mangle]
pub extern "C" fn nso_accounts_start_selected() -> u32 {
    let shared = host();
    let ids: Vec<u32> = shared
        .lock()
        .map(|h| h.accounts.iter().filter(|a| a.selected).map(|a| a.id).collect())
        .unwrap_or_default();
    let n = ids.len() as u32;
    for id in ids {
        HostRuntime::start_account(&shared, id);
    }
    n
}

#[no_mangle]
pub extern "C" fn nso_accounts_stop_selected() -> u32 {
    let shared = host();
    let Ok(mut h) = shared.lock() else { return 0 };
    let ids: Vec<u32> = h.accounts.iter().filter(|a| a.selected).map(|a| a.id).collect();
    let n = ids.len() as u32;
    for id in ids {
        h.stop_account(id);
    }
    n
}

#[no_mangle]
pub extern "C" fn nso_accounts_auto_selected(turn_on: bool) -> u32 {
    host().lock().map(|mut h| h.set_auto_selected(turn_on)).unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn nso_accounts_group_selected(group_name: *const c_char) -> u32 {
    host().lock().map(|mut h| h.set_group_selected(cstr(group_name))).unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn nso_accounts_delete_selected() -> u32 {
    let shared = host();
    let Ok(mut h) = shared.lock() else { return 0 };
    let ids: Vec<u32> = h.accounts.iter().filter(|a| a.selected).map(|a| a.id).collect();
    let n = ids.len() as u32;
    for id in ids {
        h.delete_account(id);
    }
    n
}

// ======================= CONFIG =======================

#[no_mangle]
pub extern "C" fn nso_config_save_global(
    hp_min: u8,
    mp_min: u8,
    map_id: u16,
    zone_id: u8,
    attack_range: u16,
    skill_slot: u8,
    flags: u32,
    apply_to_selected: bool,
) -> u32 {
    let cfg = GameplayConfig {
        hp_min: hp_min.clamp(5, 95),
        mp_min: mp_min.clamp(5, 95),
        map_id,
        zone_id: zone_id.min(29),
        attack_range: attack_range.clamp(50, 400),
        skill_slot: skill_slot.min(4),
        flags,
    };
    host().lock().map(|mut h| h.save_global_config(cfg, apply_to_selected)).unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn nso_config_save_account(
    id: u32,
    hp_min: u8,
    mp_min: u8,
    map_id: u16,
    zone_id: u8,
    attack_range: u16,
    skill_slot: u8,
    flags: u32,
) {
    let cfg = GameplayConfig {
        hp_min: hp_min.clamp(5, 95),
        mp_min: mp_min.clamp(5, 95),
        map_id,
        zone_id: zone_id.min(29),
        attack_range: attack_range.clamp(50, 400),
        skill_slot: skill_slot.min(4),
        flags,
    };
    if let Ok(mut h) = host().lock() { h.save_account_config(id, cfg); }
}

// ======================= SERVERS & PROXIES =======================

#[no_mangle]
pub extern "C" fn nso_server_add(
    name: *const c_char,
    host_str: *const c_char,
    port: u16,
    server_type: u8,
) -> u32 {
    host().lock().map(|mut h| h.add_server(cstr(name), cstr(host_str), port, server_type)).unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn nso_server_delete(id: u32) {
    if let Ok(mut h) = host().lock() { h.delete_server(id); }
}

#[no_mangle]
pub extern "C" fn nso_proxy_add(
    name: *const c_char,
    kind: u8,
    host_str: *const c_char,
    port: u16,
    user: *const c_char,
    pass: *const c_char,
) -> u32 {
    host()
        .lock()
        .map(|mut h| h.add_proxy(cstr(name), ProxyKind::from_u8(kind), cstr(host_str), port, cstr(user), cstr(pass)))
        .unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn nso_proxy_delete(id: u32) {
    if let Ok(mut h) = host().lock() { h.delete_proxy(id); }
}

#[no_mangle]
pub extern "C" fn nso_proxy_test(id: u32) -> *mut c_char {
    let res = host().lock().map(|mut h| h.test_proxy(id)).unwrap_or_else(|_| "Lỗi lock".into());
    to_cptr(res)
}

// ======================= VIEWER =======================

#[no_mangle]
pub extern "C" fn nso_viewer_bind(account_id: u32) {
    if let Ok(mut h) = host().lock() {
        h.bind_viewer(if account_id == 0 { None } else { Some(account_id) });
    }
}

#[no_mangle]
pub extern "C" fn nso_viewer_tap_world(wx: i32, wy: i32) {
    if let Ok(mut h) = host().lock() { h.viewer_tap_world(wx, wy); }
}

#[no_mangle]
pub extern "C" fn nso_viewer_set_input(dir: i8, jump: bool, down: bool) {
    if let Ok(mut h) = host().lock() { h.viewer_set_input(dir, jump, down); }
}

#[no_mangle]
pub extern "C" fn nso_viewer_preview_map(map_id: u16, tile_id: u8, bg_id: u8) {
    if let Ok(mut h) = host().lock() { h.enter_map_preview(map_id, tile_id, bg_id); }
}

#[no_mangle]
pub extern "C" fn nso_viewer_preview_tick() {
    if let Ok(mut h) = host().lock() { h.step_viewer_preview_tick(); }
}

#[no_mangle]
pub extern "C" fn nso_viewer_control(action: *const c_char, arg: i32) {
    if let Ok(mut h) = host().lock() { h.viewer_control(&cstr(action), arg); }
}

#[no_mangle]
pub extern "C" fn nso_viewer_select_char(char_name: *const c_char) {
    if let Ok(mut h) = host().lock() {
        if let Some(aid) = h.viewed_account_id {
            h.queue_action(aid, OutgoingAction::SelectChar(cstr(char_name)));
        }
    }
}

#[no_mangle]
pub extern "C" fn nso_viewer_send_chat(text: *const c_char) {
    let msg = cstr(text);
    if msg.trim().is_empty() { return; }
    if let Ok(mut h) = host().lock() {
        if let Some(aid) = h.viewed_account_id {
            h.queue_action(aid, OutgoingAction::ChatMap(msg));
        }
    }
}

#[no_mangle]
pub extern "C" fn nso_core_free_str(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe { let _ = CString::from_raw(ptr); }
    }
}

// ======================= PURE-RUST ORIGINAL iOS RENDERER & TOUCH FFI =======================

#[no_mangle]
pub extern "C" fn nso_ios_render_frame(w: u16, h: u16, out_len: *mut u32) -> *mut u8 {
    let mut bytes = host()
        .lock()
        .map(|mut rt| crate::ios_renderer::render_ios_frame(&mut rt, w, h))
        .unwrap_or_default();
    bytes.shrink_to_fit();
    let len = bytes.len() as u32;
    let ptr = bytes.as_mut_ptr();
    std::mem::forget(bytes);
    if !out_len.is_null() {
        unsafe { *out_len = len; }
    }
    ptr
}

#[no_mangle]
pub extern "C" fn nso_ios_free_buf(ptr: *mut u8, len: u32) {
    if !ptr.is_null() && len > 0 {
        unsafe {
            let _ = Vec::from_raw_parts(ptr, len as usize, len as usize);
        }
    }
}

#[no_mangle]
pub extern "C" fn nso_ios_touch(event_kind: u8, lx: i16, ly: i16) {
    let shared = host();
    let effect = shared
        .lock()
        .map(|mut rt| crate::ios_renderer::handle_ios_touch(&mut rt, event_kind, lx, ly))
        .unwrap_or(crate::ios_renderer::IosTouchEffect::None);
    match effect {
        crate::ios_renderer::IosTouchEffect::StartAccount(aid) => HostRuntime::start_account(&shared, aid),
        crate::ios_renderer::IosTouchEffect::ReloginAccount(aid) => HostRuntime::relogin_account(&shared, aid),
        crate::ios_renderer::IosTouchEffect::None => {}
    }
}
