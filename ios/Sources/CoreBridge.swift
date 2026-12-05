import Foundation
import Combine

// MARK: - Codable Models matching Rust HostRuntime JSON byte-for-byte

struct GameplayConfigModel: Codable, Equatable {
    var hp_min: Int
    var mp_min: Int
    var map_id: Int
    var zone_id: Int
    var range: Int
    var skill_slot: Int
    var flags: UInt32

    static let defaultConfig = GameplayConfigModel(
        hp_min: 70, mp_min: 45, map_id: 10, zone_id: 0, range: 140, skill_slot: 0,
        flags: (1 << 0) | (1 << 1) | (1 << 2) | (1 << 3) | (1 << 12) | (1 << 13)
    )

    func hasFlag(_ bit: Int) -> Bool {
        (flags & (UInt32(1) << UInt32(bit))) != 0
    }

    mutating func setFlag(_ bit: Int, _ on: Bool) {
        let mask = UInt32(1) << UInt32(bit)
        if on { flags |= mask } else { flags &= ~mask }
    }
}

struct AccountItemModel: Codable, Identifiable {
    let id: UInt32
    let selected: Bool
    let user: String
    let char: String
    let server_id: UInt32
    let server_name: String
    let ver_idx: Int
    let ver: String
    let proxy_id: UInt32
    let proxy_name: String
    let group: String
    let auto: Bool
    let phase: String
    let status: String
    let lv: Int
    let hp: Int
    let max_hp: Int
    let mp: Int
    let max_mp: Int
    let yen: Int64
    let xu: Int64
    let luong: Int
    let map_id: Int
    let map_name: String
    let zone: Int
    let rx: UInt64
    let ping: Int
    let cfg: GameplayConfigModel

    var isRunning: Bool {
        phase == "IN_GAME" || phase == "CHAR_SELECT" || phase == "AUTH" || phase == "CONNECTING"
    }
}

struct ServerItemModel: Codable, Identifiable {
    let id: UInt32
    let name: String
    let host: String
    let port: UInt16
    let server_type: UInt8
    let builtin: Bool
}

struct ProxyItemModel: Codable, Identifiable {
    let id: UInt32
    let name: String
    let kind: Int
    let kind_str: String
    let host: String
    let port: UInt16
    let user: String
    let ping: Int
    let status: String
}

struct HostStateModel: Codable {
    let online_count: Int
    let selected_count: Int
    let gdl: Bool
    let map_count: Int
    let viewed_id: UInt32?
    let global_config: GameplayConfigModel
    let accounts: [AccountItemModel]
    let servers: [ServerItemModel]
    let proxies: [ProxyItemModel]
    let logs: [String]
}

// MARK: - Viewer Live Scene Models

struct ViewerMeModel: Codable {
    let char_id: Int
    let name: String
    let lv: Int
    let hp: Int
    let max_hp: Int
    let mp: Int
    let max_mp: Int
    let yen: Int64
    let xu: Int64
    let luong: Int
    let x: Int
    let y: Int
    let dir: Int
    let head: Int
    let sel_skill: Int
    let kills: Int
}

struct ViewerCharSlotModel: Codable, Identifiable {
    var id: String { name }
    let name: String
    let sect: String
    let lv: Int
    let gender: Int
    let head: Int
}

struct ViewerWaypointModel: Codable {
    let min_x: Int
    let min_y: Int
    let max_x: Int
    let max_y: Int
}

struct ViewerMobModel: Codable, Identifiable {
    let id: Int
    let tid: Int
    let hp: Int
    let max_hp: Int
    let lv: Int
    let x: Int
    let y: Int
    let status: Int
    let is_boss: Bool
}

struct ViewerNpcModel: Codable, Identifiable {
    let id: Int
    let tid: Int
    let x: Int
    let y: Int
}

struct ViewerItemModel: Codable, Identifiable {
    let id: Int
    let tid: Int
    let x: Int
    let y: Int
}

struct ViewerPlayerModel: Codable, Identifiable {
    let id: Int
    let name: String
    let lv: Int
    let x: Int
    let y: Int
    let dir: Int
    let head: Int
}

struct ViewerFxModel: Codable {
    let kind: Int
    let x: Int
    let y: Int
    let life: Int
}

struct ViewerFloatModel: Codable {
    let x: Int
    let y: Int
    let text: String
    let heal: Bool
    let life: Int
}

struct ViewerBagItemModel: Codable, Identifiable {
    var id: Int { idx }
    let idx: Int
    let tid: Int
    let qty: Int
    let lock: Bool
}

struct ViewerZoneModel: Codable, Identifiable {
    let id: Int
    let players: Int
    let max: Int
}

struct ViewerNpcDialogModel: Codable {
    let npc_id: Int
    let title: String
    let text: String
    let options: [String]
}

struct ViewerSceneModel: Codable {
    let account_id: UInt32
    let user: String
    let auto: Bool
    let gdl: Bool
    let phase: String
    let status: String
    let ping: Int
    let rx: UInt64
    let tx: UInt64
    let map_id: Int
    let map_name: String
    let tile_id: Int
    let bg_id: Int
    let zone_id: Int
    let target_mob_id: Int
    let me: ViewerMeModel
    let char_slots: [ViewerCharSlotModel]
    let waypoints: [ViewerWaypointModel]
    let mobs: [ViewerMobModel]
    let npcs: [ViewerNpcModel]
    let items: [ViewerItemModel]
    let players: [ViewerPlayerModel]
    let effects: [ViewerFxModel]
    let floats: [ViewerFloatModel]
    let skills: [Int]
    let bag: [ViewerBagItemModel]
    let zones: [ViewerZoneModel]
    let chat: [String]
    let logs: [String]
    let npc_dialog: ViewerNpcDialogModel?
}

// MARK: - NSO Known Map Catalog (161 maps bundled)

struct NsoMapEntry: Identifiable {
    let id: Int
    let name: String

    static let popular: [NsoMapEntry] = [
        .init(id: 1, name: "Trường Hirosaki"),
        .init(id: 10, name: "Làng Kojin"),
        .init(id: 17, name: "Làng Sanzu"),
        .init(id: 22, name: "Làng Tone"),
        .init(id: 27, name: "Làng Haruna"),
        .init(id: 32, name: "Làng Chakumi"),
        .init(id: 38, name: "Rừng Đào"),
        .init(id: 43, name: "Làng Echigo"),
        .init(id: 48, name: "Làng Oshin"),
        .init(id: 72, name: "Thác Sương"),
        .init(id: 2, name: "Đồi Hoa"),
        .init(id: 3, name: "Khu Rừng Rậm"),
        .init(id: 11, name: "Cánh Đồng"),
        .init(id: 12, name: "Đèo Gió"),
        .init(id: 23, name: "Bờ Biển"),
        .init(id: 28, name: "Rừng Trúc"),
        .init(id: 39, name: "Vách Đá"),
        .init(id: 50, name: "Cổng Hang"),
        .init(id: 60, name: "Đỉnh Núi"),
        .init(id: 65, name: "Thung Lũng"),
        .init(id: 70, name: "Đồi Tuyết"),
        .init(id: 91, name: "Hang 35"),
        .init(id: 94, name: "Hang 45"),
        .init(id: 105, name: "Hang 55"),
        .init(id: 114, name: "Hang 65"),
        .init(id: 125, name: "Hang 75"),
        .init(id: 134, name: "Hang 95")
    ]

    static func displayName(_ mapId: Int) -> String {
        if let f = popular.first(where: { $0.id == mapId }) {
            return "\(f.name) (Map \(mapId))"
        }
        return "Map \(mapId)"
    }
}

// MARK: - CoreBridge (Host + Viewer FFI Coordinator)

final class CoreBridge: ObservableObject {
    @Published var hostState: HostStateModel?
    @Published var viewerScene: ViewerSceneModel?
    @Published var globalForm: GameplayConfigModel = .defaultConfig
    @Published var isViewerPresented: Bool = false

    private var hostTimer: Timer?
    private var viewerTimer: Timer?
    private var didSeedGlobalForm = false

    init() {
        let assetsDir = Bundle.main.resourceURL?.appendingPathComponent("nso_assets").path ?? ""
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let dataDir = docs?.appendingPathComponent("nsovtidol").path ?? NSTemporaryDirectory()

        assetsDir.withCString { aPtr in
            dataDir.withCString { dPtr in
                nso_host_init(aPtr, dPtr)
            }
        }
        refreshHost()
        hostTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            self?.refreshHost()
        }
    }

    deinit {
        hostTimer?.invalidate()
        viewerTimer?.invalidate()
    }

    func refreshHost() {
        guard let cPtr = nso_host_state_json() else { return }
        defer { nso_core_free_str(cPtr) }
        let str = String(cString: cPtr)
        guard let data = str.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(HostStateModel.self, from: data) else { return }
        DispatchQueue.main.async {
            self.hostState = decoded
            if !self.didSeedGlobalForm {
                self.didSeedGlobalForm = true
                self.globalForm = decoded.global_config
            }
        }
    }

    func refreshViewer() {
        guard isViewerPresented else { return }
        guard let cPtr = nso_viewer_scene_json() else { return }
        defer { nso_core_free_str(cPtr) }
        let str = String(cString: cPtr)
        if str == "null" { return }
        guard let data = str.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ViewerSceneModel.self, from: data) else { return }
        DispatchQueue.main.async {
            self.viewerScene = decoded
        }
    }

    // MARK: Viewer Lifecycle (0 FPS when closed!)

    func openViewer(accountId: UInt32) {
        nso_viewer_bind(accountId)
        isViewerPresented = true
        refreshHost()
        refreshViewer()
        viewerTimer?.invalidate()
        viewerTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.refreshViewer()
        }
    }

    func closeViewer() {
        viewerTimer?.invalidate()
        viewerTimer = nil
        isViewerPresented = false
        viewerScene = nil
        nso_viewer_bind(0)
        refreshHost()
    }

    func tapWorld(wx: Int32, wy: Int32) {
        nso_viewer_tap_world(wx, wy)
        refreshViewer()
    }

    func viewerControl(_ action: String, arg: Int32 = 0) {
        action.withCString { nso_viewer_control($0, arg) }
        refreshViewer()
    }

    func viewerSelectChar(_ name: String) {
        name.withCString { nso_viewer_select_char($0) }
        refreshViewer()
    }

    func viewerSendChat(_ text: String) {
        text.withCString { nso_viewer_send_chat($0) }
        refreshViewer()
    }

    // MARK: Account Operations

    @discardableResult
    func addAccount(
        user: String, pass: String, charName: String,
        serverId: UInt32, verIdx: UInt8, proxyId: UInt32,
        group: String, startNow: Bool
    ) -> UInt32 {
        let id = user.withCString { uP in
            pass.withCString { pP in
                charName.withCString { cP in
                    group.withCString { gP in
                        nso_account_add(uP, pP, cP, serverId, verIdx, proxyId, gP, startNow)
                    }
                }
            }
        }
        refreshHost()
        return id
    }

    func updateAccount(
        id: UInt32, user: String, pass: String, charName: String,
        serverId: UInt32, verIdx: UInt8, proxyId: UInt32, group: String
    ) {
        user.withCString { uP in
            pass.withCString { pP in
                charName.withCString { cP in
                    group.withCString { gP in
                        nso_account_update(id, uP, pP, cP, serverId, verIdx, proxyId, gP)
                    }
                }
            }
        }
        refreshHost()
    }

    func deleteAccount(_ id: UInt32) { nso_account_delete(id); refreshHost() }

    @discardableResult
    func bulkImport(_ raw: String, serverId: UInt32, verIdx: UInt8) -> UInt32 {
        let n = raw.withCString { nso_account_bulk_import($0, serverId, verIdx) }
        refreshHost()
        return n
    }

    func startAccount(_ id: UInt32) { nso_account_start(id); refreshHost() }
    func stopAccount(_ id: UInt32) { nso_account_stop(id); refreshHost() }
    func toggleAuto(_ id: UInt32) { nso_account_toggle_auto(id); refreshHost() }
    func setSelect(_ id: UInt32, _ selected: Bool) { nso_account_set_select(id, selected); refreshHost() }
    func selectAll(_ selected: Bool) { nso_accounts_select_all(selected); refreshHost() }

    @discardableResult func startSelected() -> UInt32 { let n = nso_accounts_start_selected(); refreshHost(); return n }
    @discardableResult func stopSelected() -> UInt32 { let n = nso_accounts_stop_selected(); refreshHost(); return n }
    @discardableResult func setAutoSelected(_ on: Bool) -> UInt32 { let n = nso_accounts_auto_selected(on); refreshHost(); return n }
    @discardableResult func groupSelected(_ name: String) -> UInt32 { let n = name.withCString { nso_accounts_group_selected($0) }; refreshHost(); return n }
    @discardableResult func deleteSelected() -> UInt32 { let n = nso_accounts_delete_selected(); refreshHost(); return n }

    // MARK: Config Operations

    @discardableResult
    func saveGlobalConfig(applyToSelected: Bool) -> UInt32 {
        let c = globalForm
        let n = nso_config_save_global(
            UInt8(clamping: c.hp_min),
            UInt8(clamping: c.mp_min),
            UInt16(clamping: c.map_id),
            UInt8(clamping: c.zone_id),
            UInt16(clamping: c.range),
            UInt8(clamping: c.skill_slot),
            c.flags,
            applyToSelected
        )
        refreshHost()
        return n
    }

    func saveAccountConfig(id: UInt32, cfg: GameplayConfigModel) {
        nso_config_save_account(
            id,
            UInt8(clamping: cfg.hp_min),
            UInt8(clamping: cfg.mp_min),
            UInt16(clamping: cfg.map_id),
            UInt8(clamping: cfg.zone_id),
            UInt16(clamping: cfg.range),
            UInt8(clamping: cfg.skill_slot),
            cfg.flags
        )
        refreshHost()
    }

    // MARK: Server & Proxy Operations

    func addServer(name: String, host: String, port: UInt16, serverType: UInt8) {
        name.withCString { nP in
            host.withCString { hP in
                _ = nso_server_add(nP, hP, port, serverType)
            }
        }
        refreshHost()
    }

    func deleteServer(_ id: UInt32) { nso_server_delete(id); refreshHost() }

    func addProxy(name: String, kind: UInt8, host: String, port: UInt16, user: String, pass: String) {
        name.withCString { nP in
            host.withCString { hP in
                user.withCString { uP in
                    pass.withCString { pP in
                        _ = nso_proxy_add(nP, kind, hP, port, uP, pP)
                    }
                }
            }
        }
        refreshHost()
    }

    func deleteProxy(_ id: UInt32) { nso_proxy_delete(id); refreshHost() }

    func testProxyAsync(_ id: UInt32, completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let msg: String
            if let ptr = nso_proxy_test(id) {
                msg = String(cString: ptr)
                nso_core_free_str(ptr)
            } else {
                msg = "Lỗi kiểm tra Proxy"
            }
            DispatchQueue.main.async {
                self.refreshHost()
                completion(msg)
            }
        }
    }
}
