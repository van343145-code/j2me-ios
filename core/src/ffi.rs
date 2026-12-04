//! C FFI bridge consumed directly by the iOS SwiftUI app (libnso_core.a).

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};
use std::thread;
use std::time::Duration;

use crate::manager::{AccountManager, AutoConfig};

static CORE_SINGLETON: OnceLock<Arc<Mutex<AccountManager>>> = OnceLock::new();

fn core() -> Arc<Mutex<AccountManager>> {
    CORE_SINGLETON
        .get_or_init(|| {
            let mgr = Arc::new(Mutex::new(AccountManager::new(&PathBuf::from("."))));
            let worker = Arc::clone(&mgr);
            thread::spawn(move || loop {
                if let Ok(mut guard) = worker.lock() {
                    guard.step_tick();
                }
                thread::sleep(Duration::from_millis(100));
            });
            mgr
        })
        .clone()
}

fn cstr_to_string(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

fn string_to_cptr(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn nso_core_init(maps_dir: *const c_char) {
    let dir = PathBuf::from(cstr_to_string(maps_dir));
    let _ = CORE_SINGLETON.get_or_init(|| {
        let mgr = Arc::new(Mutex::new(AccountManager::new(&dir)));
        let worker = Arc::clone(&mgr);
        thread::spawn(move || loop {
            if let Ok(mut guard) = worker.lock() {
                guard.step_tick();
            }
            thread::sleep(Duration::from_millis(100));
        });
        mgr
    });
}

#[no_mangle]
pub extern "C" fn nso_core_state_json() -> *mut c_char {
    let c = core();
    let json = c
        .lock()
        .map(|m| m.snapshot_json())
        .unwrap_or_else(|_| "{}".to_string());
    string_to_cptr(json)
}

#[no_mangle]
pub extern "C" fn nso_core_select_all(checked: bool) {
    if let Ok(mut m) = core().lock() {
        m.select_all(checked);
    }
}

#[no_mangle]
pub extern "C" fn nso_core_select_range(from_id: u32, to_id: u32) {
    if let Ok(mut m) = core().lock() {
        m.select_range(from_id, to_id);
    }
}

#[no_mangle]
pub extern "C" fn nso_core_toggle_select(id: u32, checked: bool) {
    if let Ok(mut m) = core().lock() {
        m.toggle_select(id, checked);
    }
}

#[no_mangle]
pub extern "C" fn nso_core_toggle_auto_single(id: u32) {
    if let Ok(mut m) = core().lock() {
        m.toggle_auto_single(id);
    }
}

#[no_mangle]
pub extern "C" fn nso_core_sync_auto_selected(
    turn_on: bool,
    hp_min: u8,
    mp_min: u8,
    map_id: u16,
    zone_id: u8,
    flags: u32,
) -> u32 {
    let cfg = AutoConfig {
        enabled: turn_on,
        hp_min: hp_min.clamp(10, 95),
        mp_min: mp_min.clamp(10, 95),
        map_id,
        zone_id: zone_id.min(29),
        auto_attack: (flags & (1 << 0)) != 0,
        auto_pot: (flags & (1 << 1)) != 0,
        auto_goback: (flags & (1 << 2)) != 0,
        auto_loot: (flags & (1 << 3)) != 0,
        auto_sell: (flags & (1 << 4)) != 0,
        auto_party: (flags & (1 << 5)) != 0,
        auto_buff: (flags & (1 << 6)) != 0,
        auto_elite: (flags & (1 << 7)) != 0,
        auto_cave: (flags & (1 << 8)) != 0,
        auto_pk: (flags & (1 << 9)) != 0,
        auto_clone: (flags & (1 << 10)) != 0,
        auto_upgrade: (flags & (1 << 11)) != 0,
        auto_reconnect: (flags & (1 << 12)) != 0,
    };
    if let Ok(mut m) = core().lock() {
        m.sync_auto_selected(cfg, turn_on) as u32
    } else {
        0
    }
}

/// Pass `0` to close the game window (headless 0 FPS); pass account ID (>0) to view.
#[no_mangle]
pub extern "C" fn nso_core_set_viewed(account_id: u32) {
    if let Ok(mut m) = core().lock() {
        m.set_viewed_account(if account_id == 0 { None } else { Some(account_id) });
    }
}

#[no_mangle]
pub extern "C" fn nso_core_control_viewed(action: *const c_char, arg: i32) {
    let act = cstr_to_string(action);
    if let Ok(mut m) = core().lock() {
        m.control_viewed(&act, arg);
    }
}

#[no_mangle]
pub extern "C" fn nso_core_bulk_import(lines: *const c_char) -> u32 {
    let text = cstr_to_string(lines);
    if let Ok(mut m) = core().lock() {
        m.bulk_import(&text) as u32
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn nso_core_exec_cmd(cmd: *const c_char) -> *mut c_char {
    let text = cstr_to_string(cmd);
    let reply = core()
        .lock()
        .map(|mut m| m.exec_cmd(&text))
        .unwrap_or_default();
    string_to_cptr(reply)
}

#[no_mangle]
pub extern "C" fn nso_core_free_str(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}
