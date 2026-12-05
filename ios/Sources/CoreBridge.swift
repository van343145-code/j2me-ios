import Foundation
import Combine

struct NsoServerPreset: Identifiable, Hashable {
    let id: Int
    let name: String
    let host: String
    let port: UInt16
    let serverType: UInt8

    static let all: [NsoServerPreset] = [
        .init(id: 0,  name: "Tekkan (New)",  host: "27.0.12.108",     port: 14445, serverType: 0),
        .init(id: 1,  name: "Fukiya",        host: "nj5.teamobi.com", port: 14444, serverType: 3),
        .init(id: 2,  name: "Sensha",        host: "27.0.14.122",     port: 14444, serverType: 0),
        .init(id: 3,  name: "Tone",          host: "nj5.teamobi.com", port: 14444, serverType: 0),
        .init(id: 4,  name: "Bokken",        host: "nj1.teamobi.com", port: 14444, serverType: 0),
        .init(id: 5,  name: "Shuriken",      host: "nj2.teamobi.com", port: 14444, serverType: 0),
        .init(id: 6,  name: "Tessen",        host: "nj2.teamobi.com", port: 14444, serverType: 1),
        .init(id: 7,  name: "Kunai",         host: "nj4.teamobi.com", port: 14444, serverType: 0),
        .init(id: 8,  name: "Katana",        host: "nj3.teamobi.com", port: 14444, serverType: 0),
        .init(id: 9,  name: "Sanzu",         host: "nj5.teamobi.com", port: 14444, serverType: 1),
        .init(id: 10, name: "Hirosaki",      host: "nj6.teamobi.com", port: 14444, serverType: 0),
        .init(id: 11, name: "Haruna (NEW)",  host: "nj8.teamobi.com", port: 14444, serverType: 0),
        .init(id: 99, name: "Tự nhập IP:Port", host: "",              port: 14444, serverType: 0)
    ]
}

struct WorldMobModel: Codable, Identifiable {
    let id: Int
    let name: String
    let lv: Int
    let hp: Int
    let max_hp: Int
    let x: Int
    let y: Int
    let dir: Int
    let is_boss: Bool
    let boss_kind: Int
    let hit: Int
}

struct WorldNpcModel: Codable {
    let name: String
    let x: Int
    let y: Int
    let head: Int
}

struct WorldEffectModel: Codable {
    let kind: Int
    let x: Int
    let y: Int
    let life: Int
}

struct FloatingDmgModel: Codable {
    let x: Int
    let y: Int
    let txt: String
    let heal: Bool
    let life: Int
}

struct AccountModel: Codable, Identifiable {
    let id: UInt32
    let selected: Bool
    let user: String
    let char: String
    let server: String
    let ver: String
    let state: String
    let lv: Int
    let hp: Int
    let mp: Int
    let yen: UInt64
    let kills: Int
    let x: Int
    let y: Int
    let dir: Int
    let on_ground: Bool
    let atk_tick: Int
    let head: Int
    let body: Int
    let leg: Int
    let sel_skill: Int
    let map_id: Int
    let map_name: String
    let zone: Int
    let auto: Bool
    let hp_min: Int
    let mp_min: Int
    let atk: Bool
    let pot: Bool
    let goback: Bool
    let loot: Bool
    let sell: Bool
    let pt: Bool
    let buff: Bool
    let elite: Bool
    let cave: Bool
    let pk: Bool
    let clone: Bool
    let upgrade: Bool
    let reconn: Bool
    let note: String
    let rx: UInt64
}

struct CoreSnapshot: Codable {
    let tick: UInt64
    let online_count: Int
    let auto_count: Int
    let selected_count: Int
    let total_yen: UInt64
    let boss_hp: Int
    let dark_map: Bool
    let viewed_id: UInt32?
    let viewed_tile_id: Int
    let viewed_target_idx: Int
    let viewed_chat: String
    let mobs: [WorldMobModel]
    let npcs: [WorldNpcModel]
    let effects: [WorldEffectModel]
    let dmgs: [FloatingDmgModel]
    let accounts: [AccountModel]
    let logs: [String]
}

struct AutoFormState {
    var hpMin: Int = 70
    var mpMin: Int = 50
    var mapId: Int = 10
    var zoneId: Int = 5
    var atk: Bool = true
    var pot: Bool = true
    var goback: Bool = true
    var loot: Bool = true
    var sell: Bool = false
    var pt: Bool = false
    var buff: Bool = false
    var elite: Bool = false
    var cave: Bool = false
    var pk: Bool = false
    var clone: Bool = false
    var upgrade: Bool = false
    var reconn: Bool = true

    func toBitmask() -> UInt32 {
        var mask: UInt32 = 0
        if atk     { mask |= (1 << 0) }
        if pot     { mask |= (1 << 1) }
        if goback  { mask |= (1 << 2) }
        if loot    { mask |= (1 << 3) }
        if sell    { mask |= (1 << 4) }
        if pt      { mask |= (1 << 5) }
        if buff    { mask |= (1 << 6) }
        if elite   { mask |= (1 << 7) }
        if cave    { mask |= (1 << 8) }
        if pk      { mask |= (1 << 9) }
        if clone   { mask |= (1 << 10) }
        if upgrade { mask |= (1 << 11) }
        if reconn  { mask |= (1 << 12) }
        return mask
    }
}

final class CoreBridge: ObservableObject {
    @Published var snapshot: CoreSnapshot?
    @Published var autoForm = AutoFormState()
    @Published var lastViewedId: UInt32 = 1
    @Published var darkMapMode: Bool = false

    private var timer: Timer?
    private var fastPolling: Bool = true

    init() {
        let assetDir = Bundle.main.resourceURL?.appendingPathComponent("nso_assets").path ?? ""
        assetDir.withCString { ptr in
            nso_core_init(ptr)
        }
        refresh()
        scheduleTimer(interval: 0.09)
    }

    deinit {
        timer?.invalidate()
    }

    private func scheduleTimer(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        guard let cPtr = nso_core_state_json() else { return }
        defer { nso_core_free_str(cPtr) }
        let jsonStr = String(cString: cPtr)
        guard let data = jsonStr.data(using: .utf8) else { return }
        if let decoded = try? JSONDecoder().decode(CoreSnapshot.self, from: data) {
            DispatchQueue.main.async {
                self.snapshot = decoded
                if let vid = decoded.viewed_id {
                    self.lastViewedId = vid
                    if !self.fastPolling {
                        self.fastPolling = true
                        self.scheduleTimer(interval: 0.09)
                    }
                } else if self.fastPolling {
                    // Drop UI polling to 2Hz when game window is closed (ultra low CPU/battery)
                    self.fastPolling = false
                    self.scheduleTimer(interval: 0.5)
                }
            }
        }
    }

    func selectAll(_ checked: Bool) { nso_core_select_all(checked); refresh() }
    func selectRange(_ from: UInt32, _ to: UInt32) { nso_core_select_range(from, to); refresh() }
    func toggleSelect(id: UInt32, checked: Bool) { nso_core_toggle_select(id, checked); refresh() }
    func toggleAutoSingle(id: UInt32) { nso_core_toggle_auto_single(id); refresh() }

    @discardableResult
    func syncAutoSelected(turnOn: Bool) -> UInt32 {
        let count = nso_core_sync_auto_selected(
            turnOn,
            UInt8(clamping: autoForm.hpMin),
            UInt8(clamping: autoForm.mpMin),
            UInt16(clamping: autoForm.mapId),
            UInt8(clamping: autoForm.zoneId),
            autoForm.toBitmask()
        )
        refresh()
        return count
    }

    func setViewed(_ id: UInt32) { nso_core_set_viewed(id); refresh() }

    func control(_ action: String, arg: Int32 = 0) {
        action.withCString { ptr in nso_core_control_viewed(ptr, arg) }
        refresh()
    }

    @discardableResult
    func addAndConnectTcp(
        user: String,
        pass: String,
        charName: String,
        serverName: String,
        host: String,
        port: UInt16,
        serverType: UInt8,
        versionIdx: UInt8,
        connectNow: Bool
    ) -> UInt32 {
        let newId = user.withCString { uPtr in
            pass.withCString { pPtr in
                charName.withCString { cPtr in
                    serverName.withCString { sPtr in
                        host.withCString { hPtr in
                            nso_core_add_and_connect_tcp(
                                uPtr, pPtr, cPtr, sPtr, hPtr,
                                port, serverType, versionIdx, connectNow
                            )
                        }
                    }
                }
            }
        }
        refresh()
        return newId
    }

    func connectExistingTcp(
        accountId: UInt32,
        host: String,
        port: UInt16,
        serverType: UInt8,
        user: String,
        pass: String,
        charName: String,
        versionIdx: UInt8
    ) {
        host.withCString { hPtr in
            user.withCString { uPtr in
                pass.withCString { pPtr in
                    charName.withCString { cPtr in
                        nso_core_connect_existing_tcp(
                            accountId, hPtr, port, serverType, uPtr, pPtr, cPtr, versionIdx
                        )
                    }
                }
            }
        }
        refresh()
    }

    func disconnect(id: UInt32) { nso_core_disconnect(id); refresh() }

    func sendChat(id: UInt32, text: String) {
        text.withCString { ptr in nso_core_send_chat(id, ptr) }
        refresh()
    }

    func bulkImport(_ text: String) -> UInt32 {
        let n = text.withCString { ptr in nso_core_bulk_import(ptr) }
        refresh()
        return n
    }
}
