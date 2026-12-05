//! Headless CLI diagnostic runner for NSOVTIDOL Core (desktop verification).

use std::path::PathBuf;
use nso_core::host::HostRuntime;

fn main() {
    let assets = PathBuf::from("../ios/Resources/nso_assets");
    let data = PathBuf::from("./local_data");
    let host = HostRuntime::new(&assets, &data);
    println!("NSOVTIDOL Host v1.0.0 ready: {} maps, {} servers, {} accounts", host.maps.len(), host.servers.len(), host.accounts.len());
}
