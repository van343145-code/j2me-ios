//
//  DecadeProxyManager.swift
//  J2MEEmulator
//
//  NST-aligned ProxyStore & ProxyDialer Bridge (`J2me.Host.ProxyStore`):
//  - Atomic storage in Documents/proxy_config.json (with one-time migration from decade_proxies.json)
//  - Fail-closed semantics:
//    * Corrupted/unreadable config sets `loadFailed = true` and blocks ALL connections via native bridge
//      so real IP can never leak; user can inspect/clear via "Xóa cấu hình hỏng" (`resetBroken()`)
//    * Assigning a proxy ID that no longer exists or is invalid sets `BLOCKED (-2)` in C bridge,
//      NEVER falling back to direct connection
//  - Supports per-slot ("Proxy mặc định — Ô X") AND per-tab ("Proxy riêng từng tab — Ô X") routing
//    across all 100 slots (`JVM_BRIDGE_MAX_SLOTS = 100`)
//  - Real ProxyDialer connection test (`10s DNS timeout, 12s Connect timeout`, SOCKS5/HTTP handshake)
//

import UIKit

struct ProxyItem: Codable, Equatable, Sendable {
    let id: Int
    var type: String       // "socks5" or "http"
    var host: String
    var port: Int
    var user: String
    var pass: String
    var label: String
    var lastLatencyMs: Int?
    var lastTestStatus: String?

    var isSocks5: Bool { type.lowercased() == "socks5" }
    var hasAuth: Bool { !user.isEmpty }

    var displayTitle: String {
        label.isEmpty ? "\(host):\(port)" : label
    }

    var displaySubtitle: String {
        var parts: [String] = []
        parts.append(isSocks5 ? "SOCKS5" : "HTTP")
        parts.append(hasAuth ? "👤 \(user)" : "Không mật khẩu")
        if let lat = lastLatencyMs, lat > 0 {
            parts.append("⚡ \(lat)ms")
        } else if let status = lastTestStatus, !status.isEmpty {
            parts.append("⚠️ \(status)")
        }
        return parts.joined(separator: " • ")
    }
}

struct ProxyRouteResolution: Sendable {
    let required: Bool
    let proxy: ProxyItem?
    let error: String?

    static let direct = ProxyRouteResolution(required: false, proxy: nil, error: nil)
}

private struct ProxyStorePayload: Codable {
    var version: Int
    var nextId: Int
    var proxies: [ProxyItem]
    var routes: [String: Int]
}

final class DecadeProxyManager {
    static let shared = DecadeProxyManager()

    static let schemaVersion = 2
    static let brokenDefaultMessage = "Không đọc được cấu hình proxy, chặn kết nối để không lộ IP thật"
    static let missingProxyMessage = "Ô/tab đã gán proxy nhưng proxy không còn trong danh sách"
    static let screenScope = "@screen"

    private let fileURL: URL
    private let legacyFileURL: URL
    private(set) var proxies: [ProxyItem] = []
    private var tabAssignments: [String: Int] = [:]
    private var nextId: Int = 1

    private(set) var loadFailed: Bool = false
    private(set) var brokenMessage: String = ""

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        fileURL = docs.appendingPathComponent("proxy_config.json")
        legacyFileURL = docs.appendingPathComponent("decade_proxies.json")
        loadProxies()
    }

    // MARK: - Persistence & Fail-Closed Handling

    var backupFileURL: URL {
        return fileURL.appendingPathExtension("broken")
    }

    func loadProxies() {
        let fm = FileManager.default

        if fm.fileExists(atPath: fileURL.path) {
            do {
                let data = try Data(contentsOf: fileURL)
                let decoded = try JSONDecoder().decode(ProxyStorePayload.self, from: data)
                for p in decoded.proxies {
                    guard !p.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          p.port > 0, p.port <= 65535 else {
                        throw NSError(domain: "ProxyStore", code: 1, userInfo: [NSLocalizedDescriptionKey: Self.brokenDefaultMessage])
                    }
                }
                proxies = decoded.proxies
                tabAssignments = decoded.routes
                let maxPid = proxies.map { $0.id }.max() ?? 0
                nextId = max(decoded.nextId, maxPid + 1)
                loadFailed = false
                brokenMessage = ""
                jvm_bridge_set_proxy_config_broken(0, "")
                syncAllToNative()
                return
            } catch {
                proxies = []
                tabAssignments = [:]
                nextId = 1
                loadFailed = true
                brokenMessage = Self.brokenDefaultMessage
                brokenMessage.withCString { ptr in
                    jvm_bridge_set_proxy_config_broken(1, ptr)
                }
                return
            }
        }

        // First-run migration from legacy decade_proxies.json + UserDefaults routes if present
        var migratedProxies: [ProxyItem] = []
        if fm.fileExists(atPath: legacyFileURL.path) {
            do {
                let legacyData = try Data(contentsOf: legacyFileURL)
                migratedProxies = try JSONDecoder().decode([ProxyItem].self, from: legacyData)
            } catch {
                proxies = []
                tabAssignments = [:]
                loadFailed = true
                brokenMessage = Self.brokenDefaultMessage
                brokenMessage.withCString { ptr in
                    jvm_bridge_set_proxy_config_broken(1, ptr)
                }
                return
            }
        }

        let legacyRoutes = UserDefaults.standard.dictionary(forKey: "decade_proxy_routes") as? [String: Int] ?? [:]
        proxies = migratedProxies
        tabAssignments = legacyRoutes
        nextId = (proxies.map { $0.id }.max() ?? 0) + 1
        loadFailed = false
        brokenMessage = ""
        jvm_bridge_set_proxy_config_broken(0, "")

        if !proxies.isEmpty || !tabAssignments.isEmpty {
            _ = try? writeAtomic()
        }
        syncAllToNative()
    }

    private func ensureWritable() throws {
        if loadFailed {
            throw NSError(
                domain: "ProxyStore",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Cấu hình proxy đang hỏng nên chưa lưu được. Hãy chọn \"Xóa cấu hình hỏng\" rồi gán lại."]
            )
        }
    }

    private func writeAtomic() throws {
        try ensureWritable()
        let payload = ProxyStorePayload(
            version: Self.schemaVersion,
            nextId: nextId,
            proxies: proxies,
            routes: tabAssignments
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    func saveProxies() -> Bool {
        do {
            try writeAtomic()
            return true
        } catch {
            print("[ProxyStore] Save error: \(error.localizedDescription)")
            return false
        }
    }

    /// Back up corrupted proxy_config.json and reset store cleanly (re-enables direct network).
    @discardableResult
    func resetBroken() -> String? {
        let fm = FileManager.default
        var backupPath: String? = nil
        if fm.fileExists(atPath: fileURL.path) {
            let backup = backupFileURL
            try? fm.removeItem(at: backup)
            if (try? fm.moveItem(at: fileURL, to: backup)) != nil {
                backupPath = backup.path
            } else {
                try? fm.removeItem(at: fileURL)
            }
        }
        if fm.fileExists(atPath: legacyFileURL.path) {
            try? fm.removeItem(at: legacyFileURL)
        }
        UserDefaults.standard.removeObject(forKey: "decade_proxy_routes")

        proxies = []
        tabAssignments = [:]
        nextId = 1
        loadFailed = false
        brokenMessage = ""
        jvm_bridge_set_proxy_config_broken(0, "")
        syncAllToNative()
        return backupPath
    }

    // MARK: - Validation & CRUD

    static func normalizeType(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (lower == "http" || lower == "https") ? "http" : "socks5"
    }

    static func validate(host: String, port: Int) throws {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 253, port > 0, port <= 65535 else {
            throw NSError(
                domain: "ProxyStore",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Host/port proxy không hợp lệ"]
            )
        }
    }

    @discardableResult
    func addProxy(type: String, host: String, port: Int, user: String = "", pass: String = "", label: String? = nil) -> ProxyItem? {
        guard !loadFailed else { return nil }
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, port > 0, port <= 65535 else { return nil }
        let cleanLabel = (label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? label!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "\(cleanHost):\(port)"

        let item = ProxyItem(
            id: nextId,
            type: Self.normalizeType(type),
            host: cleanHost,
            port: port,
            user: user.trimmingCharacters(in: .whitespacesAndNewlines),
            pass: pass,
            label: cleanLabel,
            lastLatencyMs: nil,
            lastTestStatus: nil
        )
        nextId += 1
        proxies.append(item)
        saveProxies()
        return item
    }

    func updateProxy(_ item: ProxyItem) {
        guard !loadFailed else { return }
        if let idx = proxies.firstIndex(where: { $0.id == item.id }) {
            proxies[idx] = item
            saveProxies()
            syncAllToNative()
        }
    }

    func routeCount(for proxyId: Int) -> Int {
        return tabAssignments.values.filter { $0 == proxyId }.count
    }

    /// Blocks deleting a proxy that is still assigned to any slot or tab (matches NST ProxyStore).
    /// Pass `forceUnassign: true` only when caller explicitly requests cascade removal.
    @discardableResult
    func deleteProxy(id: Int, forceUnassign: Bool = false) -> Bool {
        guard !loadFailed else { return false }
        let assignedCount = routeCount(for: id)
        if assignedCount > 0 && !forceUnassign {
            return false
        }
        proxies.removeAll { $0.id == id }
        if forceUnassign {
            tabAssignments = tabAssignments.filter { $0.value != id }
        }
        saveProxies()
        syncAllToNative()
        return true
    }

    func findById(_ id: Int) -> ProxyItem? {
        return proxies.first { $0.id == id }
    }

    // MARK: - Bulk Import

    func importProxies(text: String, defaultType: String = "socks5") -> Int {
        guard !loadFailed else { return 0 }
        let lines = text.components(separatedBy: .newlines)
        var count = 0

        for rawLine in lines {
            if let parsed = parseLine(rawLine, defaultType: defaultType),
               addProxy(type: parsed.type, host: parsed.host, port: parsed.port, user: parsed.user, pass: parsed.pass, label: parsed.label) != nil {
                count += 1
            }
        }
        return count
    }

    private func parseLine(_ rawLine: String, defaultType: String) -> (type: String, host: String, port: Int, user: String, pass: String, label: String)? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { return nil }

        var curType = Self.normalizeType(defaultType)
        var body = line
        if body.lowercased().hasPrefix("socks5://") {
            curType = "socks5"
            body = String(body.dropFirst(9))
        } else if body.lowercased().hasPrefix("http://") {
            curType = "http"
            body = String(body.dropFirst(7))
        }

        var host = ""
        var port = 0
        var user = ""
        var pass = ""

        if body.contains("@") {
            let parts = body.components(separatedBy: "@")
            if parts.count == 2 {
                let auth = parts[0].components(separatedBy: ":")
                user = auth.first ?? ""
                pass = auth.count > 1 ? auth[1] : ""
                let hp = parts[1].components(separatedBy: ":")
                host = hp.first ?? ""
                port = Int(hp.count > 1 ? hp[1] : "") ?? 0
            }
        } else {
            let parts = body.components(separatedBy: ":")
            if parts.count >= 2 {
                host = parts[0]
                port = Int(parts[1]) ?? 0
                if parts.count >= 4 {
                    user = parts[2]
                    pass = parts[3...].joined(separator: ":")
                }
            }
        }

        host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, port > 0, port <= 65535 else { return nil }
        return (curType, host, port, user, pass, "\(host):\(port)")
    }

    // MARK: - Testing Proxy (NST ProxyDialer: 10s DNS, 12s Connect, real handshake)

    func testProxy(item: ProxyItem, completion: @escaping (Bool, Int?, String?) -> Void) {
        let ptype: Int32 = item.isSocks5 ? 0 : 1
        let host = item.host
        let port = Int32(item.port)
        let user = item.user
        let pass = item.pass
        let pid = item.id

        DispatchQueue.global(qos: .userInitiated).async {
            var latencyMs: Int32 = 0
            var errBuf = [CChar](repeating: 0, count: 256)
            let rc: Int32 = host.withCString { hPtr in
                user.withCString { uPtr in
                    pass.withCString { pPtr in
                        jvm_bridge_test_proxy(ptype, hPtr, port, uPtr, pPtr, &latencyMs, &errBuf, Int32(errBuf.count))
                    }
                }
            }
            let errStr = String(cString: errBuf)
            let ok = (rc == 0)
            let lat = Int(latencyMs)

            DispatchQueue.main.async { [weak self] in
                if let self = self, var updated = self.findById(pid) {
                    if ok {
                        updated.lastLatencyMs = lat
                        updated.lastTestStatus = "OK (\(lat)ms)"
                    } else {
                        updated.lastLatencyMs = nil
                        updated.lastTestStatus = "Lỗi"
                    }
                    self.updateProxy(updated)
                }
                completion(ok, ok ? lat : nil, ok ? nil : (errStr.isEmpty ? "Kết nối thất bại" : errStr))
            }
        }
    }

    // MARK: - Per-Slot & Per-Tab Fail-Closed Routing

    static func routeKey(appId: String, slot: Int, tabPrefix: String?) -> String {
        let cleanApp = appId.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = (tabPrefix != nil && !tabPrefix!.isEmpty) ? tabPrefix! : screenScope
        return "\(cleanApp)\u{1F}\(slot)\u{1F}\(scope)"
    }

    func route(appId: String, slot: Int, tabPrefix: String?) -> ProxyRouteResolution {
        if loadFailed {
            return ProxyRouteResolution(required: true, proxy: nil, error: brokenMessage.isEmpty ? Self.brokenDefaultMessage : brokenMessage)
        }

        if let prefix = tabPrefix, !prefix.isEmpty {
            let tKey = Self.routeKey(appId: appId, slot: slot, tabPrefix: prefix)
            if let pid = tabAssignments[tKey], pid > 0 {
                if let p = findById(pid), !p.host.isEmpty, p.port > 0, p.port <= 65535 {
                    return ProxyRouteResolution(required: true, proxy: p, error: nil)
                }
                return ProxyRouteResolution(required: true, proxy: nil, error: Self.missingProxyMessage)
            }
        }

        let sKey = Self.routeKey(appId: appId, slot: slot, tabPrefix: nil)
        if let pid = tabAssignments[sKey], pid > 0 {
            if let p = findById(pid), !p.host.isEmpty, p.port > 0, p.port <= 65535 {
                return ProxyRouteResolution(required: true, proxy: p, error: nil)
            }
            return ProxyRouteResolution(required: true, proxy: nil, error: Self.missingProxyMessage)
        }

        return .direct
    }

    func assignScreen(appId: String, slot: Int, proxyId: Int?) {
        guard !loadFailed else { return }
        let key = Self.routeKey(appId: appId, slot: slot, tabPrefix: nil)
        if let pid = proxyId, pid > 0 {
            tabAssignments[key] = pid
        } else {
            tabAssignments.removeValue(forKey: key)
        }
        saveProxies()
        syncToNative(appId: appId, slot: slot)
    }

    func proxyIdForScreen(appId: String, slot: Int) -> Int? {
        let key = Self.routeKey(appId: appId, slot: slot, tabPrefix: nil)
        if let pid = tabAssignments[key], pid > 0 { return pid }
        return nil
    }

    func proxyForScreen(appId: String, slot: Int) -> ProxyItem? {
        guard let pid = proxyIdForScreen(appId: appId, slot: slot) else { return nil }
        return findById(pid)
    }

    func assignTab(appId: String, slot: Int, tabPrefix: String, proxyId: Int?) {
        guard !loadFailed else { return }
        let key = Self.routeKey(appId: appId, slot: slot, tabPrefix: tabPrefix)
        if let pid = proxyId, pid > 0 {
            tabAssignments[key] = pid
        } else {
            tabAssignments.removeValue(forKey: key)
        }
        saveProxies()
        syncToNative(appId: appId, slot: slot)
    }

    func assignTabs(appId: String, slot: Int, tabPrefixes: [String], proxyId: Int?) {
        guard !loadFailed else { return }
        for prefix in tabPrefixes {
            let key = Self.routeKey(appId: appId, slot: slot, tabPrefix: prefix)
            if let pid = proxyId, pid > 0 {
                tabAssignments[key] = pid
            } else {
                tabAssignments.removeValue(forKey: key)
            }
        }
        saveProxies()
        syncToNative(appId: appId, slot: slot)
    }

    func proxyIdForTab(appId: String, slot: Int, tabPrefix: String) -> Int? {
        let key = Self.routeKey(appId: appId, slot: slot, tabPrefix: tabPrefix)
        if let pid = tabAssignments[key], pid > 0 { return pid }
        return nil
    }

    func proxyForTab(appId: String, slot: Int, tabPrefix: String) -> ProxyItem? {
        guard let pid = proxyIdForTab(appId: appId, slot: slot, tabPrefix: tabPrefix) else { return nil }
        return findById(pid)
    }

    func listAssignedRoutes() -> [String: Int] {
        return tabAssignments
    }

    // MARK: - Native Bridge Synchronization (All 100 slots, Fail-Closed)

    func syncToNative(appId: String, slot: Int) {
        if loadFailed {
            brokenMessage.withCString { ptr in
                jvm_bridge_set_proxy_config_broken(1, ptr)
            }
            return
        }

        guard slot >= 0 && slot < Int(JVM_BRIDGE_MAX_SLOTS) else { return }

        jvm_bridge_clear_tab_proxies(Int32(slot))

        // 1. Screen default route (Direct, Valid Proxy, or BLOCKED fail-closed if assigned proxy missing)
        let screenKey = Self.routeKey(appId: appId, slot: slot, tabPrefix: nil)
        if let spid = tabAssignments[screenKey], spid > 0 {
            if let sp = findById(spid), !sp.host.isEmpty, sp.port > 0, sp.port <= 65535 {
                let ptype: Int32 = sp.isSocks5 ? 0 : 1
                sp.host.withCString { hPtr in
                    sp.user.withCString { uPtr in
                        sp.pass.withCString { pPtr in
                            jvm_bridge_set_slot_proxy(Int32(slot), ptype, hPtr, Int32(sp.port), uPtr, pPtr)
                        }
                    }
                }
            } else {
                Self.missingProxyMessage.withCString { msgPtr in
                    jvm_bridge_set_slot_proxy(Int32(slot), -2, msgPtr, 0, "", "")
                }
            }
        } else {
            jvm_bridge_set_slot_proxy(Int32(slot), -1, "", 0, "", "")
        }

        // 2. Per-tab routes for this slot
        for (k, pid) in tabAssignments where pid > 0 {
            let parts = k.components(separatedBy: "\u{1F}")
            guard parts.count == 3, parts[0] == appId, Int(parts[1]) == slot else { continue }
            let prefix = parts[2]
            guard prefix != Self.screenScope, !prefix.isEmpty else { continue }

            if let tp = findById(pid), !tp.host.isEmpty, tp.port > 0, tp.port <= 65535 {
                let ptype: Int32 = tp.isSocks5 ? 0 : 1
                prefix.withCString { prefPtr in
                    tp.host.withCString { hPtr in
                        tp.user.withCString { uPtr in
                            tp.pass.withCString { pPtr in
                                jvm_bridge_set_tab_proxy(Int32(slot), prefPtr, ptype, hPtr, Int32(tp.port), uPtr, pPtr)
                            }
                        }
                    }
                }
            } else {
                prefix.withCString { prefPtr in
                    Self.missingProxyMessage.withCString { msgPtr in
                        jvm_bridge_set_tab_proxy(Int32(slot), prefPtr, -2, msgPtr, 0, "", "")
                    }
                }
            }
        }
    }

    func syncAllToNative() {
        if loadFailed {
            brokenMessage.withCString { ptr in
                jvm_bridge_set_proxy_config_broken(1, ptr)
            }
            return
        }
        let sessions = activeGameViewController?.tabSessions ?? []
        for session in sessions {
            syncToNative(appId: session.appName, slot: session.slotIndex)
        }
    }

    func disconnectActiveSockets(for slot: Int) {
        jvm_bridge_disconnect_slot_sockets(Int32(slot))
    }
}
