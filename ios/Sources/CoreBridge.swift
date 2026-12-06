import Foundation
import Combine

// MARK: - Codable Models matching Rust HostRuntime v1.1.0 JSON byte-for-byte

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

struct CmdExecResponseModel: Codable {
    let out: String
    let ui: String
}

// MARK: - Real GameData SmallImage & PartInfo Viewer Models

struct SmallRectModel: Codable {
    let id: Int
    let b: Int // 0..4 for Big0..Big4, or -1 for dynamic cache/img/<id>.png
    let x: Int
    let y: Int
    let w: Int
    let h: Int
    let dx: Int
    let dy: Int
}

struct PartSetModel: Codable {
    let h: SmallRectModel?
    let b: SmallRectModel?
    let l: SmallRectModel?
    let w: SmallRectModel?
}

struct ViewerMeModel: Codable {
    let char_id: Int
    let name: String
    let lv: Int
    let hp: Int
    let max_hp: Int
    let mp: Int
    let max_mp: Int
    let exp: Int64
    let yen: Int64
    let xu: Int64
    let luong: Int
    let x: Int
    let y: Int
    let vx: Int
    let vy: Int
    let dir: Int
    let head: Int
    let anim: Int
    let on_ground: Bool
    let jump_cnt: Int
    let in_water: Bool
    let hp_pots: Int
    let mp_pots: Int
    let sel_skill: Int
    let kills: Int
    let parts: PartSetModel?
}

struct ViewerCharSlotModel: Codable, Identifiable {
    var id: String { name }
    let name: String
    let sect: String
    let lv: Int
    let gender: Int
    let head: Int
    let parts: PartSetModel?
}

struct ViewerWaypointModel: Codable {
    let min_x: Int
    let min_y: Int
    let max_x: Int
    let max_y: Int
}

struct MobSubRectModel: Codable {
    let x: Int
    let y: Int
    let w: Int
    let h: Int
    let dx: Int
    let dy: Int
}

struct ViewerMobModel: Codable, Identifiable {
    let id: Int
    let tid: Int
    let name: String
    let hp: Int
    let max_hp: Int
    let lv: Int
    let x: Int
    let y: Int
    let status: Int
    let is_boss: Bool
    let lvl_boss: Int
    let hit: Bool?
    let f: [MobSubRectModel]?
}

struct ViewerNpcModel: Codable, Identifiable {
    let id: Int
    let tid: Int
    let name: String
    let x: Int
    let y: Int
    let parts: PartSetModel?
}

struct ViewerItemModel: Codable, Identifiable {
    let id: Int
    let tid: Int
    let name: String
    let x: Int
    let y: Int
    let icon: SmallRectModel?
}

struct ViewerPlayerModel: Codable, Identifiable {
    let id: Int
    let name: String
    let lv: Int
    let x: Int
    let y: Int
    let dir: Int
    let head: Int
    let parts: PartSetModel?
}

struct ViewerFxModel: Codable {
    let kind: Int
    let x: Int
    let y: Int
    let dir: Int?
    let age: Int?
    let life: Int
    let img: SmallRectModel?
}

struct ViewerProjectileModel: Codable {
    let x: Int
    let y: Int
    let tx: Int
    let ty: Int
    let dir: Int
    let kind: Int
    let age: Int
    let img: SmallRectModel?
}

struct ViewerFloatModel: Codable {
    let x: Int
    let y: Int
    let text: String
    let heal: Bool
    let life: Int
}

struct ViewerSkillModel: Codable, Identifiable {
    let id: Int
    let name: String
    let cd_left: Int?
    let cd_total: Int?
    let icon: SmallRectModel?
}

struct ViewerBagItemModel: Codable, Identifiable {
    var id: Int { idx }
    let idx: Int
    let tid: Int
    let name: String
    let qty: Int
    let lock: Bool
    let icon: SmallRectModel?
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
    let server_name: String
    let ver: String
    let auto: Bool
    let cfg_flags: UInt32
    let gdl: Bool
    let preview: Bool
    let phase: String
    let status: String
    let ping: Int
    let rx: UInt64
    let tx: UInt64
    let img_cache: String
    let mob_cache: String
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
    let projectiles: [ViewerProjectileModel]?
    let floats: [ViewerFloatModel]
    let skills: [ViewerSkillModel]
    let bag: [ViewerBagItemModel]
    let zones: [ViewerZoneModel]
    let chat: [String]
    let logs: [String]
    let npc_dialog: ViewerNpcDialogModel?
}

// MARK: - NSO Map Catalog (161 maps bundled from NSOVTIDOL.jar)

struct NsoMapEntry: Identifiable {
    let id: Int
    let name: String

    static let popular: [NsoMapEntry] = [
        .init(id: 10, name: "Làng Kojin"),
        .init(id: 58, name: "Sân sau đền Orochi"),
        .init(id: 22, name: "Làng Tone"),
        .init(id: 27, name: "Làng Haruna"),
        .init(id: 72, name: "Thác Sương"),
        .init(id: 1, name: "Trường Hirosaki"),
        .init(id: 17, name: "Làng Sanzu"),
        .init(id: 32, name: "Làng Chakumi"),
        .init(id: 38, name: "Rừng Đào"),
        .init(id: 43, name: "Làng Echigo"),
        .init(id: 48, name: "Làng Oshin"),
        .init(id: 70, name: "Đồi Tuyết"),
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

    static func shortName(_ mapId: Int) -> String {
        if let f = popular.first(where: { $0.id == mapId }) {
            return f.name
        }
        return "Map \(mapId)"
    }
}

// MARK: - CoreBridge

final class CoreBridge: ObservableObject {
    @Published var hostState: HostStateModel?
    @Published var viewerScene: ViewerSceneModel?
    @Published var viewerSceneTimestamp: TimeInterval = Date().timeIntervalSince1970
    @Published var globalForm: GameplayConfigModel = .defaultConfig
    @Published var isViewerPresented: Bool = false
    /// True when the user toggled "Tắt / Ẩn UI Xem Game (0 FPS)" — GPU canvas & 30Hz viewer polling stop completely while all Rust TCP sessions keep running!
    @Published var isHeadlessUiHidden: Bool = false
    /// Remembers the last viewed live account so 1 tap on "Hiện UI Game" attaches straight back with zero relogin!
    @Published var lastViewedAccountId: UInt32? = nil

    private var hostTimer: Timer?
    private var viewerTimer: Timer?
    private var didSeedGlobalForm = false
    private var isOledLowPower = false
    let cacheRoot: String

    init() {
        let assetsDir = Bundle.main.resourceURL?.appendingPathComponent("nso_assets").path ?? ""
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let dataDir = docs?.appendingPathComponent("nsovtidol").path ?? NSTemporaryDirectory()
        self.cacheRoot = (dataDir as NSString).appendingPathComponent("cache")

        assetsDir.withCString { aPtr in
            dataDir.withCString { dPtr in
                nso_host_init(aPtr, dPtr)
            }
        }
        refreshHost()
        rescheduleHostTimer()
    }

    deinit {
        hostTimer?.invalidate()
        viewerTimer?.invalidate()
    }

    private func rescheduleHostTimer() {
        hostTimer?.invalidate()
        // Ultra-low-power adaptive polling:
        // - 3.5s in 0 FPS Headless / OLED screen-off mode (near-zero CPU while Rust sockets run at full speed)
        // - 2.0s while actively watching the 30Hz game viewport
        // - 0.8s while browsing QLTK account list
        let interval: TimeInterval = isOledLowPower ? 3.5 : (isViewerPresented ? 2.0 : 0.8)
        hostTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refreshHost()
        }
    }

    func setOledLowPower(_ enabled: Bool) {
        if isOledLowPower == enabled { return }
        isOledLowPower = enabled
        if enabled && isViewerPresented {
            hideGameUiToHeadless()
        } else {
            rescheduleHostTimer()
        }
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
        guard isViewerPresented && !isHeadlessUiHidden else { return }
        nso_viewer_preview_tick()
        guard let cPtr = nso_viewer_scene_json() else { return }
        defer { nso_core_free_str(cPtr) }
        let str = String(cString: cPtr)
        if str == "null" { return }
        guard let data = str.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ViewerSceneModel.self, from: data) else { return }
        DispatchQueue.main.async {
            self.viewerScene = decoded
            self.viewerSceneTimestamp = Date().timeIntervalSince1970
        }
    }

    // MARK: Viewer Lifecycle (TRUE 0 FPS GPU + 0 Hz Viewer Polling when hidden/closed — ALL Rust game sessions keep running!)

    func openViewer(accountId: UInt32) {
        lastViewedAccountId = accountId
        isHeadlessUiHidden = false
        nso_viewer_bind(accountId)
        isViewerPresented = true
        rescheduleHostTimer()
        refreshHost()
    }

    func focusRustViewport(accountId: UInt32) {
        lastViewedAccountId = accountId
        isHeadlessUiHidden = false
        nso_viewer_bind(accountId)
        refreshHost()
    }

    func openOfflineMapViewer(mapId: UInt16 = 10) {
        isHeadlessUiHidden = false
        nso_viewer_bind(UInt32.max)
        nso_viewer_preview_map(mapId, 0, 255)
        isViewerPresented = true
        rescheduleHostTimer()
        refreshHost()
    }

    /// Tắt / Ẩn UI Xem Game về TRUE 0 FPS GPU mà đăng nhập / chọn nhân vật / Auto / ReLogin / TCP Rust vẫn chạy 100%!
    func hideGameUiToHeadless() {
        nso_viewer_set_input(0, false, false)
        viewerTimer?.invalidate()
        viewerTimer = nil
        isHeadlessUiHidden = true
        isViewerPresented = false
        viewerScene = nil
        rescheduleHostTimer()
        refreshHost()
    }

    /// Hiện lại UI Xem Game ngay tức thì vào nick đang chạy gần nhất (không đăng nhập lại, không mất kết nối!).
    func resumeGameUi() {
        if let targetId = lastViewedAccountId,
           let accs = hostState?.accounts,
           accs.contains(where: { $0.id == targetId }) {
            openViewer(accountId: targetId)
            return
        }
        if let online = hostState?.accounts.first(where: { $0.isRunning }) ?? hostState?.accounts.first {
            openViewer(accountId: online.id)
        } else {
            isHeadlessUiHidden = false
            rescheduleHostTimer()
            refreshHost()
        }
    }

    func closeViewer() {
        hideGameUiToHeadless()
    }

    func closeFullscreenToPortrait() {
        isViewerPresented = false
        rescheduleHostTimer()
        refreshHost()
    }

    func tapWorld(wx: Int32, wy: Int32) {
        nso_viewer_tap_world(wx, wy)
        refreshViewer()
    }

    func setInput(dir: Int8, jump: Bool, down: Bool = false) {
        nso_viewer_set_input(dir, jump, down)
    }

    func enterMapPreview(mapId: UInt16, tileId: UInt8 = 0, bgId: UInt8 = 255) {
        nso_viewer_preview_map(mapId, tileId, bgId)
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
        if id > 0 {
            lastViewedAccountId = id
            nso_viewer_bind(id)
        }
        refreshHost()
        return id
    }

    /// Nhập TK / MK / Server ngay tại MainForm QLTK -> tự điền & tự đăng nhập vào UI Xem Game iOS Gốc (Rust)!
    @discardableResult
    func quickLoginFromMainForm(user: String, pass: String, serverId: UInt32, verIdx: UInt8) -> UInt32 {
        let trimmedUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty else { return 0 }
        if let existing = hostState?.accounts.first(where: { $0.user.caseInsensitiveCompare(trimmedUser) == .orderedSame }) {
            updateAccount(
                id: existing.id,
                user: trimmedUser,
                pass: pass,
                charName: existing.char,
                serverId: serverId,
                verIdx: verIdx,
                proxyId: existing.proxy_id,
                group: existing.group
            )
            lastViewedAccountId = existing.id
            nso_viewer_bind(existing.id)
            nso_account_start(existing.id)
            refreshHost()
            return existing.id
        } else {
            return addAccount(
                user: trimmedUser,
                pass: pass,
                charName: "",
                serverId: serverId,
                verIdx: verIdx,
                proxyId: 0,
                group: "",
                startNow: true
            )
        }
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

    func startAccount(_ id: UInt32) {
        lastViewedAccountId = id
        nso_viewer_bind(id)
        nso_account_start(id)
        refreshHost()
    }
    func stopAccount(_ id: UInt32) { nso_account_stop(id); refreshHost() }
    func reloginAccount(_ id: UInt32) {
        lastViewedAccountId = id
        nso_viewer_bind(id)
        nso_account_relogin(id)
        refreshHost()
    }
    func toggleAuto(_ id: UInt32) { nso_account_toggle_auto(id); refreshHost() }
    func setSelect(_ id: UInt32, _ selected: Bool) { nso_account_set_select(id, selected); refreshHost() }
    func selectAll(_ selected: Bool) { nso_accounts_select_all(selected); refreshHost() }

    @discardableResult func startSelected() -> UInt32 { let n = nso_accounts_start_selected(); refreshHost(); return n }
    @discardableResult func stopSelected() -> UInt32 { let n = nso_accounts_stop_selected(); refreshHost(); return n }
    @discardableResult func reloginSelected() -> UInt32 { let n = nso_accounts_relogin_selected(); refreshHost(); return n }

    @Published var cmdLines: [String] = [
        "[RUST CMD] Lõi NSOVTIDOL Rust siêu nhẹ sẵn sàng (0 FPS headless).",
        "Gõ 'help' hoặc chạm nút lệnh nhanh ở trên (st, start all, rl all, sv, 0fps...)."
    ]

    @discardableResult
    func execCmd(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let jsonStr: String
        if let ptr = trimmed.withCString({ nso_cmd_exec($0) }) {
            jsonStr = String(cString: ptr)
            nso_core_free_str(ptr)
        } else {
            jsonStr = "{\"out\":\"Lỗi gọi Rust CMD\",\"ui\":\"\"}"
        }
        var outText = jsonStr
        var uiAction = ""
        if let data = jsonStr.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(CmdExecResponseModel.self, from: data) {
            outText = decoded.out
            uiAction = decoded.ui
        }
        if uiAction == "clear" {
            cmdLines = ["[RUST CMD] Đã xóa màn hình."]
        } else {
            cmdLines.append("$ \(trimmed)")
            for line in outText.components(separatedBy: "\n") {
                cmdLines.append(line)
            }
            if cmdLines.count > 160 {
                cmdLines.removeFirst(cmdLines.count - 160)
            }
        }
        if uiAction.hasPrefix("view:"), let idVal = UInt32(uiAction.dropFirst(5)) {
            openViewer(accountId: idVal)
        }
        refreshHost()
        return uiAction
    }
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
