mod server;

use std::env;
use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use nso_core::manager::{spawn_live_tcp_session, AccountManager};
use nso_core::protocol::ProtocolVersion;

fn resolve_assets_dir() -> PathBuf {
    let candidates = [
        PathBuf::from("assets"),
        PathBuf::from("../assets"),
        env::current_exe()
            .ok()
            .and_then(|p| p.parent().map(|d| d.join("assets")))
            .unwrap_or_else(|| PathBuf::from("assets")),
        env::current_exe()
            .ok()
            .and_then(|p| p.parent().and_then(|d| d.parent()).and_then(|d| d.parent()).map(|d| d.join("assets")))
            .unwrap_or_else(|| PathBuf::from("assets")),
    ];
    for c in candidates {
        if c.join("maps").exists() {
            return c;
        }
    }
    PathBuf::from("assets")
}

fn main() {
    let assets_dir = resolve_assets_dir();
    let maps_dir = assets_dir.join("maps");
    let shared = Arc::new(Mutex::new(AccountManager::new(&maps_dir)));

    // Background multi-session physics & auto loop (10Hz)
    {
        let worker = Arc::clone(&shared);
        thread::spawn(move || loop {
            if let Ok(mut mgr) = worker.lock() {
                mgr.step_tick();
            }
            thread::sleep(Duration::from_millis(100));
        });
    }

    let port = env::var("NSO_PORT").unwrap_or_else(|_| "8787".to_string());
    let bind_addr = format!("0.0.0.0:{}", port);
    match server::start_http_server(Arc::clone(&shared), assets_dir.clone(), &bind_addr) {
        Ok(()) => {
            println!("============================================================");
            println!(" NSOVTIDOL QLTK Core (Rust Multi-Instance + Terrain Physics)");
            println!("============================================================");
            println!(" Assets dir : {}", assets_dir.display());
            println!(" Web/LAN UI : http://127.0.0.1:{}", port);
            println!(" iPhone LAN : http://<IP-MAY-TINH>:{} (mo tren Safari)", port);
            println!(" Go 'help' de xem lenh CMD, go 'quit' de thoat.");
            println!("------------------------------------------------------------");
        }
        Err(e) => {
            eprintln!("Khong mo duoc cong {}: {}", bind_addr, e);
        }
    }

    // Interactive QLTK CMD Console
    let stdin = io::stdin();
    print!("qltk> ");
    let _ = io::stdout().flush();
    for line in stdin.lock().lines().flatten() {
        let cmd = line.trim();
        if cmd.eq_ignore_ascii_case("quit") || cmd.eq_ignore_ascii_case("exit") {
            break;
        }
        if cmd.starts_with("connect ") {
            let p: Vec<&str> = cmd.split_whitespace().collect();
            if p.len() >= 5 {
                let id = p[1].parse::<u32>().unwrap_or(1);
                let (host, port_num) = p[2]
                    .split_once(':')
                    .map(|(h, pr)| (h.to_string(), pr.parse::<u16>().unwrap_or(14444)))
                    .unwrap_or((p[2].to_string(), 14444));
                let user = p[3].to_string();
                let pass = p[4].to_string();
                let ver = ProtocolVersion::from_str_code(p.get(5).copied().unwrap_or("251"));
                spawn_live_tcp_session(Arc::clone(&shared), id, host, port_num, 0, user, pass, String::new(), ver);
                println!("Dang khoi chay phien TCP that cho TK #{}...", id);
            } else {
                println!("Cu phap: connect <id> <host:port> <user> <pass> [188|217|251]");
            }
        } else if !cmd.is_empty() {
            if let Ok(mut mgr) = shared.lock() {
                let reply = mgr.exec_cmd(cmd);
                if !reply.is_empty() {
                    println!("{}", reply);
                }
            }
        }
        print!("qltk> ");
        let _ = io::stdout().flush();
    }
}
