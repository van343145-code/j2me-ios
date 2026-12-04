import Foundation
import Combine

struct AccountModel: Codable, Identifiable {
    let id: UInt32
    let selected: Bool
    let user: String
    let char: String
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

    init() {
        let assetDir = Bundle.main.resourceURL?.appendingPathComponent("nso_assets").path ?? ""
        assetDir.withCString { ptr in
            nso_core_init(ptr)
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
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
                }
            }
        }
    }

    func selectAll(_ checked: Bool) {
        nso_core_select_all(checked)
        refresh()
    }

    func selectRange(_ from: UInt32, _ to: UInt32) {
        nso_core_select_range(from, to)
        refresh()
    }

    func toggleSelect(id: UInt32, checked: Bool) {
        nso_core_toggle_select(id, checked)
        refresh()
    }

    func toggleAutoSingle(id: UInt32) {
        nso_core_toggle_auto_single(id)
        refresh()
    }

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

    func setViewed(_ id: UInt32) {
        nso_core_set_viewed(id)
        refresh()
    }

    func control(_ action: String, arg: Int32 = 0) {
        action.withCString { ptr in
            nso_core_control_viewed(ptr, arg)
        }
        refresh()
    }

    func bulkImport(_ text: String) -> UInt32 {
        let n = text.withCString { ptr in
            nso_core_bulk_import(ptr)
        }
        refresh()
        return n
    }
}
