//! Zero-dependency local HTTP + JSON Control Server & Asset Host for QLTK Desktop/iPhone LAN.

use std::fs;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;

use nso_core::manager::{spawn_live_tcp_session, AccountManager, AutoConfig};
use nso_core::protocol::ProtocolVersion;

const WEB_UI_HTML: &str = include_str!("web_ui.html");

pub fn start_http_server(
    shared: Arc<Mutex<AccountManager>>,
    assets_dir: PathBuf,
    bind_addr: &str,
) -> std::io::Result<()> {
    let listener = TcpListener::bind(bind_addr)?;
    thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let mgr = Arc::clone(&shared);
            let assets = assets_dir.clone();
            thread::spawn(move || handle_client(stream, mgr, assets));
        }
    });
    Ok(())
}

fn handle_client(
    mut stream: TcpStream,
    shared: Arc<Mutex<AccountManager>>,
    assets_dir: PathBuf,
) {
    let mut buf = vec![0u8; 32768];
    let Ok(n) = stream.read(&mut buf) else { return };
    if n == 0 {
        return;
    }
    let req = String::from_utf8_lossy(&buf[..n]);
    let first_line = req.lines().next().unwrap_or("");
    let mut parts = first_line.split_whitespace();
    let method = parts.next().unwrap_or("GET");
    let path = parts.next().unwrap_or("/");

    if method == "GET" && (path == "/" || path.starts_with("/?")) {
        write_response(&mut stream, "200 OK", "text/html; charset=utf-8", WEB_UI_HTML.as_bytes());
        return;
    }

    if method == "GET" && path == "/api/state" {
        let json = shared
            .lock()
            .map(|m| m.snapshot_json())
            .unwrap_or_else(|_| "{}".to_string());
        write_response(&mut stream, "200 OK", "application/json", json.as_bytes());
        return;
    }

    if method == "GET" && path.starts_with("/api/map/") {
        let mid: u16 = path["/api/map/".len()..].parse().unwrap_or(10);
        let json = shared
            .lock()
            .map(|m| {
                let tm = m.maps.get_or_default(mid);
                let mut s = format!("{{\"w\":{},\"h\":{},\"g\":[", tm.width, tm.height);
                for (i, &v) in tm.tiles.iter().enumerate() {
                    if i > 0 {
                        s.push(',');
                    }
                    s.push_str(&v.to_string());
                }
                s.push_str("]}");
                s
            })
            .unwrap_or_else(|_| "{}".to_string());
        write_response(&mut stream, "200 OK", "application/json", json.as_bytes());
        return;
    }

    if method == "GET" && path.starts_with("/assets/") {
        let fname = &path["/assets/".len()..];
        if !fname.contains("..") && !fname.contains('/') && !fname.contains('\\') {
            let full = assets_dir.join(fname);
            if let Ok(bytes) = fs::read(&full) {
                write_response(&mut stream, "200 OK", "image/png", &bytes);
                return;
            }
        }
        write_response(&mut stream, "404 Not Found", "text/plain", b"Not Found");
        return;
    }

    if method == "POST" && path == "/api/action" {
        let body = req.split("\r\n\r\n").nth(1).unwrap_or("");
        handle_action(body, &shared);
        write_response(&mut stream, "200 OK", "application/json", b"{\"ok\":true}");
        return;
    }

    write_response(&mut stream, "404 Not Found", "text/plain", b"Not Found");
}

fn handle_action(body: &str, shared: &Arc<Mutex<AccountManager>>) {
    let op = json_str(body, "op").unwrap_or_default();
    match op.as_str() {
        "select_all" => {
            let checked = json_bool(body, "checked").unwrap_or(true);
            if let Ok(mut m) = shared.lock() {
                m.select_all(checked);
            }
        }
        "select_range" => {
            let from = json_int(body, "from").unwrap_or(1) as u32;
            let to = json_int(body, "to").unwrap_or(5) as u32;
            if let Ok(mut m) = shared.lock() {
                m.select_range(from, to);
            }
        }
        "toggle_select" => {
            let id = json_int(body, "id").unwrap_or(0) as u32;
            let checked = json_bool(body, "checked").unwrap_or(true);
            if let Ok(mut m) = shared.lock() {
                m.toggle_select(id, checked);
            }
        }
        "toggle_auto" => {
            let id = json_int(body, "id").unwrap_or(0) as u32;
            if let Ok(mut m) = shared.lock() {
                m.toggle_auto_single(id);
            }
        }
        "sync_auto" => {
            let turn_on = json_bool(body, "turn_on").unwrap_or(true);
            let cfg = AutoConfig {
                enabled: turn_on,
                hp_min: (json_int(body, "hp_min").unwrap_or(70)).clamp(10, 95) as u8,
                mp_min: (json_int(body, "mp_min").unwrap_or(50)).clamp(10, 95) as u8,
                map_id: json_int(body, "map_id").unwrap_or(10) as u16,
                zone_id: (json_int(body, "zone_id").unwrap_or(5)).clamp(0, 29) as u8,
                auto_attack: json_bool(body, "atk").unwrap_or(true),
                auto_pot: json_bool(body, "pot").unwrap_or(true),
                auto_goback: json_bool(body, "goback").unwrap_or(true),
                auto_loot: json_bool(body, "loot").unwrap_or(true),
                auto_sell: json_bool(body, "sell").unwrap_or(false),
                auto_party: json_bool(body, "pt").unwrap_or(false),
                auto_buff: json_bool(body, "buff").unwrap_or(false),
                auto_elite: json_bool(body, "elite").unwrap_or(false),
                auto_cave: json_bool(body, "cave").unwrap_or(false),
                auto_pk: json_bool(body, "pk").unwrap_or(false),
                auto_clone: json_bool(body, "clone").unwrap_or(false),
                auto_upgrade: json_bool(body, "upgrade").unwrap_or(false),
                auto_reconnect: json_bool(body, "reconn").unwrap_or(true),
            };
            if let Ok(mut m) = shared.lock() {
                m.sync_auto_selected(cfg, turn_on);
            }
        }
        "set_viewed" => {
            let id = json_int(body, "id").unwrap_or(0) as u32;
            if let Ok(mut m) = shared.lock() {
                m.set_viewed_account(if id == 0 { None } else { Some(id) });
            }
        }
        "control" => {
            let act = json_str(body, "action").unwrap_or_default();
            let arg = json_int(body, "arg").unwrap_or(0);
            if let Ok(mut m) = shared.lock() {
                m.control_viewed(&act, arg);
            }
        }
        "toggle_dark" => {
            if let Ok(mut m) = shared.lock() {
                m.dark_map = !m.dark_map;
            }
        }
        "bulk_import" => {
            let text = json_str(body, "text").unwrap_or_default();
            if let Ok(mut m) = shared.lock() {
                m.bulk_import(&text);
            }
        }
        "cmd" => {
            let cmd = json_str(body, "cmd").unwrap_or_default();
            if let Ok(mut m) = shared.lock() {
                let out = m.exec_cmd(&cmd);
                m.push_log(format!("> {} => {}", cmd, out.replace('\n', " | ")));
            }
        }
        "connect_tcp" => {
            let id = json_int(body, "id").unwrap_or(1) as u32;
            let host = json_str(body, "host").unwrap_or_default();
            let port = json_int(body, "port").unwrap_or(14444) as u16;
            let user = json_str(body, "user").unwrap_or_default();
            let pass = json_str(body, "pass").unwrap_or_default();
            let ch = json_str(body, "char").unwrap_or_default();
            let ver = ProtocolVersion::from_str_code(&json_str(body, "ver").unwrap_or_else(|| "251".into()));
            if !host.is_empty() {
                spawn_live_tcp_session(Arc::clone(shared), id, host, port, 0, user, pass, ch, ver);
            }
        }
        _ => {}
    }
}

fn write_response(stream: &mut TcpStream, status: &str, ctype: &str, body: &[u8]) {
    let header = format!(
        "HTTP/1.1 {}\r\nContent-Type: {}\r\nContent-Length: {}\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n",
        status,
        ctype,
        body.len()
    );
    let _ = stream.write_all(header.as_bytes());
    let _ = stream.write_all(body);
    let _ = stream.flush();
}

// Tiny zero-dependency JSON field extractors for flat API objects.
fn find_key_value<'a>(body: &'a str, key: &str) -> Option<&'a str> {
    let pat = format!("\"{}\":", key);
    let idx = body.find(&pat)? + pat.len();
    Some(body[idx..].trim_start())
}

fn json_str(body: &str, key: &str) -> Option<String> {
    let rest = find_key_value(body, key)?;
    if !rest.starts_with('"') {
        return None;
    }
    let mut out = String::new();
    let mut chars = rest[1..].chars();
    while let Some(c) = chars.next() {
        match c {
            '\\' => match chars.next() {
                Some('n') => out.push('\n'),
                Some('r') => out.push('\r'),
                Some('t') => out.push('\t'),
                Some('"') => out.push('"'),
                Some('\\') => out.push('\\'),
                Some(o) => out.push(o),
                None => break,
            },
            '"' => return Some(out),
            o => out.push(o),
        }
    }
    Some(out)
}

fn json_int(body: &str, key: &str) -> Option<i32> {
    let rest = find_key_value(body, key)?;
    let num: String = rest
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '-')
        .collect();
    num.parse::<i32>().ok()
}

fn json_bool(body: &str, key: &str) -> Option<bool> {
    let rest = find_key_value(body, key)?;
    if rest.starts_with("true") {
        Some(true)
    } else if rest.starts_with("false") {
        Some(false)
    } else {
        None
    }
}
