import SwiftUI
import UIKit

// MARK: - Complete NSOVTIDOL.jar Asset Cache (All 334 real maps, bg, tiles, mini-tiles, Big0..4, HD, del, u, dark_t + dynamic server PNGs)

final class NsoAssetCache {
    static let shared = NsoAssetCache()
    private var uiImages: [String: UIImage] = [:]
    private var croppedUIImages: [String: UIImage] = [:]
    private var slicedImages: [String: Image] = [:]
    private var maps: [Int: (w: Int, h: Int, tiles: [UInt8])] = [:]

    /// Loads PNG from `nso_assets/<subdir>/<name>.png` (case-sensitive for iOS APFS!).
    func uiImage(subdir: String, name: String) -> UIImage? {
        let key = "\(subdir)/\(name)"
        if let c = uiImages[key] { return c }
        let fullSub = subdir.isEmpty ? "nso_assets" : "nso_assets/\(subdir)"
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: fullSub),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        uiImages[key] = img
        return img
    }

    func swiftImage(subdir: String, name: String) -> Image? {
        let key = "full_\(subdir)/\(name)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(subdir: subdir, name: name)?.cgImage else { return nil }
        let im = Image(decorative: cg, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return im
    }

    func crop(subdir: String, sheet: String, rect: CGRect, cacheKey: String) -> Image? {
        if let c = slicedImages[cacheKey] { return c }
        guard let cg = uiImage(subdir: subdir, name: sheet)?.cgImage else { return nil }
        let clamped = rect.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard clamped.width >= 1, clamped.height >= 1, let sub = cg.cropping(to: clamped) else { return nil }
        let im = Image(decorative: sub, scale: 1.0).interpolation(.none)
        slicedImages[cacheKey] = im
        return im
    }

    func cropUIImage(subdir: String, sheet: String, rect: CGRect, cacheKey: String) -> UIImage? {
        if let c = croppedUIImages[cacheKey] { return c }
        guard let cg = uiImage(subdir: subdir, name: sheet)?.cgImage else { return nil }
        let clamped = rect.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard clamped.width >= 1, clamped.height >= 1, let sub = cg.cropping(to: clamped) else { return nil }
        let out = UIImage(cgImage: sub)
        croppedUIImages[cacheKey] = out
        return out
    }

    /// Resolves a REAL server SmallImage (from Big0..Big4 atlas OR dynamic `cache/img/<id>.png`) along with its true pixel size.
    func smallImageWithSize(_ sr: SmallRectModel, cacheDir: String) -> (Image, CGSize)? {
        if sr.b >= 0 && sr.b <= 4 && sr.w > 0 && sr.h > 0 {
            let rect = CGRect(x: sr.x, y: sr.y, width: sr.w, height: sr.h)
            guard let im = crop(subdir: "img", sheet: "Big\(sr.b)", rect: rect, cacheKey: "si_\(sr.id)_\(sr.b)_\(sr.x)_\(sr.y)") else { return nil }
            return (im, CGSize(width: sr.w, height: sr.h))
        }
        guard sr.id >= 0, !cacheDir.isEmpty else { return nil }
        guard let ui = smallUIImage(sr, cacheDir: cacheDir), let cg = ui.cgImage else { return nil }
        let key = "dyn_\(sr.id)"
        if let c = slicedImages[key] { return (c, CGSize(width: cg.width, height: cg.height)) }
        let im = Image(decorative: cg, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return (im, CGSize(width: cg.width, height: cg.height))
    }

    func smallImage(_ sr: SmallRectModel, cacheDir: String) -> Image? {
        smallImageWithSize(sr, cacheDir: cacheDir)?.0
    }

    func smallUIImage(_ sr: SmallRectModel, cacheDir: String) -> UIImage? {
        if sr.b >= 0 && sr.b <= 4 && sr.w > 0 && sr.h > 0 {
            let rect = CGRect(x: sr.x, y: sr.y, width: sr.w, height: sr.h)
            return cropUIImage(subdir: "img", sheet: "Big\(sr.b)", rect: rect, cacheKey: "siu_\(sr.id)_\(sr.b)_\(sr.x)_\(sr.y)")
        }
        guard sr.id >= 0, !cacheDir.isEmpty else { return nil }
        let key = "dynu_\(sr.id)"
        if let c = croppedUIImages[key] { return c }
        let path = "\(cacheDir)/\(sr.id).png"
        guard let ui = UIImage(contentsOfFile: path) else { return nil }
        croppedUIImages[key] = ui
        return ui
    }

    /// Real 24x24 NSO tile from `t/<1..5>.png` or `dark_t/<1..4>.png` (in GDL mode).
    func tile(tileId: Int, index: Int, dark: Bool) -> Image? {
        guard index > 0 else { return nil }
        let tid = max(1, min(5, tileId))
        let sub = (dark && tid <= 4) ? "dark_t" : "t"
        let key = "tile_\(sub)_\(tid)_\(index)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(subdir: sub, name: "\(tid)")?.cgImage else { return nil }
        let y = (index - 1) * 24
        guard y >= 0, y + 24 <= cg.height else { return nil }
        guard let subCg = cg.cropping(to: CGRect(x: 0, y: y, width: 24, height: 24)) else { return nil }
        let im = Image(decorative: subCg, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return im
    }

    /// Real 4x4 miniature tile from `t/mini_<1..5>.png` for authentic NSO minimap!
    func miniTile(tileId: Int, index: Int) -> Image? {
        guard index > 0 else { return nil }
        let tid = max(1, min(5, tileId))
        let key = "mtile_\(tid)_\(index)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(subdir: "t", name: "mini_\(tid)")?.cgImage else { return nil }
        let sz = min(cg.width, 4)
        let y = (index - 1) * sz
        guard sz > 0, y >= 0, y + sz <= cg.height else { return nil }
        guard let subCg = cg.cropping(to: CGRect(x: 0, y: y, width: sz, height: sz)) else { return nil }
        let im = Image(decorative: subCg, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return im
    }

    func map(_ mapId: Int) -> (w: Int, h: Int, tiles: [UInt8])? {
        if let cached = maps[mapId] { return cached }
        guard let url = Bundle.main.url(forResource: "\(mapId)", withExtension: nil, subdirectory: "nso_assets/maps"),
              let data = try? Data(contentsOf: url), data.count > 2 else { return nil }
        let w = Int(data[0])
        let h = Int(data[1])
        guard w > 0, h > 0, data.count >= 2 + w * h else { return nil }
        let entry = (w: w, h: h, tiles: Array(data[2..<(2 + w * h)]))
        maps[mapId] = entry
        return entry
    }
}

// MARK: - Exact NSO Class_cn Background Layer & Sky Tables (17 real themes!)

private enum NsoBgTables {
    // Exact Class_cn.d[bgId][0..3] decoded directly from NSOVTIDOL's Class_cn.java!
    static let layers: [[Int]] = [
        [0, 0, 0, 0],     // 0: Kojin / Day
        [1, 1, 1, 1],     // 1: Village 1
        [0, 0, 0, 0],     // 2: Night
        [2, 2, 2, 2],     // 3: Tone / Sea
        [3, 3, 3, 3],     // 4: Plains
        [4, -1, -1, 4],   // 5: Cave
        [5, 5, 5, -1],    // 6: Snow / Haruna
        [6, 6, 6, 5],     // 7: Waterfall / Thác Sương
        [7, 7, -1, -1],   // 8: Dark Forest
        [8, 8, 8, 7],     // 9: Sunset / Rừng Đào
        [9, -1, -1, 8],   // 10: Underground
        [10, -1, -1, 9],  // 11: Canyon
        [11, -1, -1, -1], // 12: Mist
        [13, 13, -1, -1], // 13: Night Cave
        [14, 14, 14, -1], // 14: Sky Mountain
        [15, 15, -1, -1], // 15: Lava / Red Cave
        [16, 16, 16, -1]  // 16: Dusk
    ]

    // Exact Class_cn.i[bgId] RGB sky colors decoded directly from NSOVTIDOL's Class_cn.java!
    static let skyHex: [UInt32] = [
        0x55AAEE, 0x4880F8, 0x101010, 0x1FC3F5, 0x1FC3F5,
        0x000000, 0xA0D8F8, 0x268DC6, 0x171808, 0xFFBFBC,
        0x000000, 0x139CAA, 0x139CAA, 0x000000, 0x4A7EB5,
        0x2E100A, 0x426A84
    ]

    static func skyColor(_ bgId: Int) -> Color {
        let idx = max(0, min(skyHex.count - 1, bgId))
        let hex = skyHex[idx]
        return Color(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

// MARK: - Fullscreen Responsive Real-Data GameViewScreen

struct GameViewScreen: View {
    @ObservedObject var bridge: CoreBridge

    @State private var joystickOffset: CGSize = .zero
    @State private var lastSentDir: Int8 = 0
    @State private var showBagSheet = false
    @State private var showZoneSheet = false
    @State private var showPreviewMapPicker = false
    @State private var previewMapId: Int = 10
    @State private var showChatBar = false
    @State private var chatDraft = ""

    private let headRects: [CGRect] = [
        CGRect(x: 27,  y: 36,  width: 24, height: 22),
        CGRect(x: 27,  y: 0,   width: 24, height: 19),
        CGRect(x: 27,  y: 81,  width: 24, height: 22),
        CGRect(x: 29,  y: 124, width: 23, height: 16),
        CGRect(x: 232, y: 55,  width: 23, height: 25),
        CGRect(x: 231, y: 191, width: 24, height: 26)
    ]
    private let bodyRects: [CGRect] = [
        CGRect(x: 167, y: 3,  width: 18, height: 16),
        CGRect(x: 167, y: 30, width: 17, height: 12)
    ]
    private let legRects: [CGRect] = [
        CGRect(x: 161, y: 19, width: 24, height: 11),
        CGRect(x: 167, y: 42, width: 20, height: 10),
        CGRect(x: 143, y: 17, width: 18, height: 13)
    ]
    private let fxRects: [CGRect] = [
        CGRect(x: 114, y: 99,  width: 29, height: 33),
        CGRect(x: 160, y: 81,  width: 27, height: 26),
        CGRect(x: 113, y: 131, width: 28, height: 24),
        CGRect(x: 0,   y: 25,  width: 32, height: 33),
        CGRect(x: 211, y: 19,  width: 33, height: 33)
    ]
    private let skillIconRects: [CGRect] = [
        CGRect(x: 66,  y: 120, width: 16, height: 16),
        CGRect(x: 82,  y: 152, width: 16, height: 16),
        CGRect(x: 82,  y: 120, width: 16, height: 16),
        CGRect(x: 114, y: 120, width: 16, height: 16),
        CGRect(x: 130, y: 120, width: 16, height: 16)
    ]
    private let del9Tails: [CGRect] = [
        CGRect(x: 0, y: 0, width: 75, height: 58),
        CGRect(x: 75, y: 0, width: 60, height: 56),
        CGRect(x: 135, y: 0, width: 55, height: 53),
        CGRect(x: 0, y: 58, width: 63, height: 55)
    ]
    private let del5Tails: [CGRect] = [
        CGRect(x: 0, y: 0, width: 38, height: 40),
        CGRect(x: 38, y: 0, width: 33, height: 41),
        CGRect(x: 70, y: 0, width: 30, height: 40)
    ]

    var body: some View {
        let scene = bridge.viewerScene
        let allAccs = bridge.hostState?.accounts ?? []

        VStack(spacing: 0) {
            // Top Action Bar: < > Switch Nick, Auto, GDL, Map/Bag/Zone, Close
            HStack(spacing: 6) {
                Button {
                    stepAccount(delta: -1, accounts: allAccs, currentId: scene?.account_id)
                } label: {
                    Image(systemName: "chevron.left").font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .disabled(allAccs.count <= 1)

                VStack(alignment: .leading, spacing: 1) {
                    Text(scene != nil ? (scene!.me.name.isEmpty ? scene!.user : scene!.me.name) : "Game Viewer")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if let s = scene {
                        Text(s.preview ? "Xem Map #\(s.map_id) (Offline)" : "\(s.phase) · \(s.ping >= 0 ? "\(s.ping)ms" : "—") · RX \(s.rx)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(s.preview ? Color.cyan : Color.gray)
                            .lineLimit(1)
                    }
                }

                Button {
                    stepAccount(delta: 1, accounts: allAccs, currentId: scene?.account_id)
                } label: {
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .disabled(allAccs.count <= 1)

                Spacer(minLength: 2)

                if let s = scene {
                    if s.preview {
                        Button("Đổi Map") {
                            previewMapId = s.map_id
                            showPreviewMapPicker = true
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(Color.cyan)

                        Button("Kết nối") {
                            bridge.viewerControl("exit_preview")
                            bridge.startAccount(s.account_id)
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(Color.green)
                    } else {
                        Button(s.auto ? "Auto" : "Tay") {
                            bridge.toggleAuto(s.account_id)
                            bridge.refreshViewer()
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(s.auto ? Color.green : Color.gray)
                    }

                    Button("GDL") {
                        bridge.viewerControl("toggle_gdl")
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.bordered)
                    .tint(s.gdl ? Color.orange : Color.blue)

                    if s.phase == "IN_GAME" {
                        Button { showBagSheet = true } label: {
                            Image(systemName: "bag.fill").font(.caption)
                        }
                        .buttonStyle(.bordered)

                        Button("K\(s.zone_id)") {
                            bridge.viewerControl("zones")
                            showZoneSheet = true
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.bordered)
                    }
                }

                Button("Đóng") {
                    bridge.closeViewer()
                }
                .font(.caption.bold())
                .buttonStyle(.borderedProminent)
                .tint(Color.red)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(red: 0.08, green: 0.09, blue: 0.12))

            // Main Phase-Aware Viewport
            if let s = scene {
                if s.phase == "IN_GAME" || s.preview {
                    inGameViewport(scene: s)
                } else if s.phase == "CHAR_SELECT" {
                    charSelectScreen(scene: s)
                } else {
                    connectionStatusScreen(scene: s)
                }
            } else {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Đang gắn kết vào phiên game...").foregroundColor(.white)
                }
            }

            if showChatBar {
                HStack(spacing: 8) {
                    TextField("Nhập chat trong map...", text: $chatDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("Gửi") {
                        bridge.viewerSendChat(chatDraft)
                        chatDraft = ""
                        showChatBar = false
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(UIColor.secondarySystemBackground))
            }
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showBagSheet) { bagSheet }
        .sheet(isPresented: $showZoneSheet) { zoneSheet }
        .sheet(isPresented: $showPreviewMapPicker, onDismiss: {
            bridge.enterMapPreview(mapId: UInt16(previewMapId))
        }) {
            MapPickerSheet(selectedMapId: $previewMapId)
        }
    }

    private func stepAccount(delta: Int, accounts: [AccountItemModel], currentId: UInt32?) {
        guard accounts.count > 1, let cid = currentId,
              let idx = accounts.firstIndex(where: { $0.id == cid }) else { return }
        let next = (idx + delta + accounts.count) % accounts.count
        bridge.openViewer(accountId: accounts[next].id)
    }

    // MARK: - Offline / Connecting / Auth / Error Screen + Offline 161-Map Explorer Entry

    private func connectionStatusScreen(scene: ViewerSceneModel) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: scene.phase == "ERROR" ? "wifi.exclamationmark" : (scene.phase == "OFFLINE" ? "power" : "network"))
                .font(.system(size: 44))
                .foregroundColor(scene.phase == "ERROR" ? Color.red : (scene.phase == "OFFLINE" ? Color.gray : Color.cyan))

            Text(scene.user)
                .font(.title3.bold())
                .foregroundColor(.white)

            Text(scene.status)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            HStack(spacing: 10) {
                Button {
                    bridge.startAccount(scene.account_id)
                } label: {
                    Label("Kết nối Server thật", systemImage: "play.fill")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)

                if scene.phase != "OFFLINE" {
                    Button {
                        bridge.stopAccount(scene.account_id)
                    } label: {
                        Label("Dừng", systemImage: "stop.fill").font(.subheadline.bold())
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.red)
                }
            }

            Button {
                bridge.enterMapPreview(mapId: UInt16(scene.map_id))
            } label: {
                Label("Thử địa hình 161 Map thật (Offline)", systemImage: "map.fill")
                    .font(.caption.bold())
            }
            .buttonStyle(.bordered)
            .tint(Color.cyan)

            if !scene.logs.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(scene.logs.suffix(12).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 160)
                .background(Color.white.opacity(0.06))
                .cornerRadius(10)
                .padding(.horizontal, 16)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.05, green: 0.06, blue: 0.09))
    }

    // MARK: - Real Character Selection Screen

    private func charSelectScreen(scene: ViewerSceneModel) -> some View {
        VStack(spacing: 16) {
            Text("Chọn Nhân Vật · \(scene.user)")
                .font(.headline)
                .foregroundColor(.yellow)
                .padding(.top, 20)

            if scene.char_slots.isEmpty {
                Text("Tài khoản chưa có nhân vật nào trên máy chủ này.")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            } else {
                ForEach(scene.char_slots) { slot in
                    Button {
                        bridge.viewerSelectChar(slot.name)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.fill").font(.title2).foregroundColor(.cyan)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.name).font(.headline).foregroundColor(.white)
                                Text("Phái: \(slot.sect.isEmpty ? "Chưa nhập học" : slot.sect) · Lv.\(slot.lv)")
                                    .font(.caption).foregroundColor(.gray)
                            }
                            Spacer()
                            Text("Vào game →").font(.caption.bold()).foregroundColor(.green)
                        }
                        .padding(14)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(12)
                    }
                    .padding(.horizontal, 16)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.05, green: 0.07, blue: 0.11))
    }

    // MARK: - Authentic Full-Asset Live World Viewport + Smooth 20Hz Controls

    private func inGameViewport(scene: ViewerSceneModel) -> some View {
        GeometryReader { geo in
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    Canvas { context, size in
                        renderWorld(
                            context: &context,
                            size: size,
                            now: timeline.date.timeIntervalSince1970,
                            scene: scene
                        )
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { val in
                            let dx = abs(val.translation.width)
                            let dy = abs(val.translation.height)
                            if dx < 14 && dy < 14 {
                                handleWorldTap(at: val.location, viewSize: geo.size, scene: scene)
                            }
                        }
                )

                // Live NPC Dialog Overlay
                if let dlg = scene.npc_dialog {
                    VStack(spacing: 8) {
                        HStack {
                            Text(dlg.title).font(.caption.bold()).foregroundColor(.yellow)
                            Spacer()
                            Button("✕") { bridge.viewerControl("close_dialog") }
                                .font(.caption.bold()).foregroundColor(.white)
                        }
                        Text(dlg.text)
                            .font(.caption)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !dlg.options.isEmpty {
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach(Array(dlg.options.enumerated()), id: \.offset) { idx, opt in
                                        Button {
                                            bridge.viewerControl("npc_choice", arg: Int32(idx))
                                        } label: {
                                            Text("\(idx + 1). \(opt)")
                                                .font(.caption.bold())
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(8)
                                                .background(Color.blue.opacity(0.35))
                                                .foregroundColor(.white)
                                                .cornerRadius(6)
                                        }
                                    }
                                }
                            }
                            .frame(maxHeight: 150)
                        }
                    }
                    .padding(12)
                    .background(Color.black.opacity(0.86))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.yellow, lineWidth: 1))
                    .cornerRadius(10)
                    .padding(.horizontal, 24)
                }

                // Dead / Revive Banner when real HP == 0
                if !scene.preview && scene.me.hp <= 0 {
                    VStack(spacing: 10) {
                        Text("NHÂN VẬT ĐÃ TỬ NẠN").font(.headline).foregroundColor(.red)
                        HStack(spacing: 10) {
                            Button("Về làng") { bridge.viewerControl("revive_town") }.buttonStyle(.borderedProminent)
                            Button("Hồi sinh tại chỗ") { bridge.viewerControl("revive_here") }
                                .buttonStyle(.bordered).tint(Color.orange)
                        }
                    }
                    .padding(14)
                    .background(Color.black.opacity(0.82))
                    .cornerRadius(12)
                }

                // Interactive Real HD Touch Controls Overlay
                VStack(spacing: 0) {
                    Spacer()

                    if let lastChat = scene.chat.last {
                        Text(lastChat)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.62))
                            .cornerRadius(6)
                            .padding(.bottom, 4)
                    }

                    HStack(alignment: .bottom, spacing: 8) {
                        // Left: Smooth Continuous Analog Joystick + Jump + Chat + Waypoint
                        HStack(alignment: .bottom, spacing: 6) {
                            ZStack {
                                if let base = NsoAssetCache.shared.uiImage(subdir: "hd", name: "analog1") {
                                    Image(uiImage: base).interpolation(.none).resizable().frame(width: 72, height: 72).opacity(0.84)
                                }
                                if let knob = NsoAssetCache.shared.uiImage(subdir: "hd", name: "analog2") {
                                    Image(uiImage: knob).interpolation(.none).resizable().frame(width: 32, height: 32).offset(joystickOffset)
                                }
                            }
                            .frame(width: 76, height: 76)
                            .contentShape(Circle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let dx = max(-25, min(25, val.location.x - 38))
                                        let dy = max(-25, min(25, val.location.y - 38))
                                        joystickOffset = CGSize(width: dx, height: dy)
                                        let dir: Int8 = dx < -7 ? -1 : (dx > 7 ? 1 : 0)
                                        let jump = dy < -14
                                        if dir != lastSentDir || jump {
                                            lastSentDir = dir
                                            bridge.setInput(dir: dir, jump: jump)
                                        }
                                    }
                                    .onEnded { _ in
                                        joystickOffset = .zero
                                        lastSentDir = 0
                                        bridge.setInput(dir: 0, jump: false)
                                    }
                            )

                            VStack(spacing: 6) {
                                if !scene.waypoints.isEmpty {
                                    Button("Qua Map") { bridge.viewerControl("waypoint") }
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .background(Color.cyan.opacity(0.8))
                                        .foregroundColor(.black)
                                        .cornerRadius(5)
                                }
                                if !scene.preview {
                                    Button { showChatBar.toggle() } label: {
                                        if let img = NsoAssetCache.shared.uiImage(subdir: "hd", name: "chat") {
                                            Image(uiImage: img).interpolation(.none).resizable().frame(width: 28, height: 28)
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, 4)
                        }

                        Spacer(minLength: 4)

                        // Right: Jump + Focus + 5 Real Skill Icons + Big Attack Button
                        VStack(alignment: .trailing, spacing: 5) {
                            HStack(spacing: 8) {
                                Button {
                                    bridge.setInput(dir: lastSentDir, jump: true)
                                } label: {
                                    Text("Nhảy ↑")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(Color.black.opacity(0.62))
                                        .foregroundColor(.yellow)
                                        .cornerRadius(6)
                                }
                                Button { bridge.viewerControl("focus") } label: {
                                    if let img = NsoAssetCache.shared.uiImage(subdir: "hd", name: "focus") {
                                        Image(uiImage: img).interpolation(.none).resizable().frame(width: 26, height: 26)
                                    }
                                }
                            }

                            HStack(alignment: .bottom, spacing: 4) {
                                ForEach(0..<5, id: \.self) { idx in
                                    Button {
                                        bridge.viewerControl("skill", arg: Int32(idx))
                                    } label: {
                                        ZStack {
                                            if let slot = NsoAssetCache.shared.uiImage(subdir: "hd", name: "skill") {
                                                Image(uiImage: slot).interpolation(.none).resizable().frame(width: 32, height: 32)
                                            }
                                            if idx < scene.skills.count, let sr = scene.skills[idx].icon,
                                               let realIcon = NsoAssetCache.shared.smallUIImage(sr, cacheDir: scene.img_cache) {
                                                Image(uiImage: realIcon).interpolation(.none).resizable().frame(width: 20, height: 20)
                                            } else if let fallback = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big4", rect: skillIconRects[idx], cacheKey: "sk_\(idx)") {
                                                Image(uiImage: fallback).interpolation(.none).resizable().frame(width: 20, height: 20)
                                            }
                                        }
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(scene.me.sel_skill == idx ? Color.yellow : Color.clear, lineWidth: 1.5)
                                        )
                                    }
                                }

                                Button {
                                    bridge.viewerControl("skill", arg: Int32(scene.me.sel_skill))
                                } label: {
                                    ZStack {
                                        if let big = NsoAssetCache.shared.uiImage(subdir: "hd", name: "btnlBig0") {
                                            Image(uiImage: big).interpolation(.none).resizable().frame(width: 52, height: 52)
                                        }
                                        let sIdx = abs(scene.me.sel_skill) % 5
                                        if sIdx < scene.skills.count, let sr = scene.skills[sIdx].icon,
                                           let realIcon = NsoAssetCache.shared.smallUIImage(sr, cacheDir: scene.img_cache) {
                                            Image(uiImage: realIcon).interpolation(.none).resizable().frame(width: 26, height: 26)
                                        } else if let icon = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big4", rect: skillIconRects[sIdx], cacheKey: "sk_\(sIdx)") {
                                            Image(uiImage: icon).interpolation(.none).resizable().frame(width: 26, height: 26)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private func computeCamera(size: CGSize, scene: ViewerSceneModel) -> (zoom: CGFloat, camX: CGFloat, camY: CGFloat) {
        let zoom = max(1.15, min(2.0, size.width / 300.0))
        let vw = size.width / zoom
        let vh = size.height / zoom
        let map = NsoAssetCache.shared.map(scene.map_id) ?? NsoAssetCache.shared.map(10)
        let mapPxW = CGFloat((map?.w ?? 80) * 24)
        let mapPxH = CGFloat((map?.h ?? 14) * 24)
        let camX: CGFloat = mapPxW <= vw
            ? (mapPxW - vw) * 0.5
            : max(0, min(mapPxW - vw, CGFloat(scene.me.x) - vw * 0.48))
        let camY: CGFloat = mapPxH <= vh
            ? (mapPxH - vh)
            : max(0, min(mapPxH - vh, CGFloat(scene.me.y) - vh * 0.68))
        return (zoom, camX, camY)
    }

    private func handleWorldTap(at pt: CGPoint, viewSize: CGSize, scene: ViewerSceneModel) {
        let (zoom, camX, camY) = computeCamera(size: viewSize, scene: scene)
        let wx = Int32(pt.x / zoom + camX)
        let wy = Int32(pt.y / zoom + camY)
        bridge.tapWorld(wx: wx, wy: wy)
    }

    // MARK: - Complete Authentic NSOVTIDOL World Renderer

    private func renderWorld(context: inout GraphicsContext, size: CGSize, now: TimeInterval, scene: ViewerSceneModel) {
        let cache = NsoAssetCache.shared
        let mapData = cache.map(scene.map_id) ?? cache.map(10)
        let tid = max(1, min(5, scene.tile_id))
        let (zoom, camX, camY) = computeCamera(size: size, scene: scene)
        let vw = size.width / zoom
        let vh = size.height / zoom

        context.drawLayer { (world: inout GraphicsContext) in
            world.scaleBy(x: zoom, y: zoom)
            guard let map = mapData else { return }

            // 1. Real 17-Theme Sky + Exact 4-Layer Parallax from Class_cn.d & Class_cn.i!
            if scene.gdl {
                world.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(Color(red: 0.03, green: 0.04, blue: 0.07)))
            } else {
                let bgId = max(0, min(NsoBgTables.layers.count - 1, scene.bg_id))
                world.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(NsoBgTables.skyColor(bgId)))
                let row = NsoBgTables.layers[bgId]
                let speeds: [CGFloat] = [0.42, 0.28, 0.16, 0.08]
                let yFracs: [CGFloat] = [0.54, 0.42, 0.28, 0.08]
                // Draw back-to-front: layer 3 (sky/clouds) -> 2 (far mountain) -> 1 (mid hills) -> 0 (near trees)
                for layerIdx in [3, 2, 1, 0] {
                    let assetNum = row[layerIdx]
                    if assetNum < 0 { continue }
                    let bname = "bg\(layerIdx)\(assetNum)"
                    if let ui = cache.uiImage(subdir: "bg", name: bname),
                       let im = cache.swiftImage(subdir: "bg", name: bname), ui.size.width > 0 {
                        let lw = ui.size.width
                        let lh = ui.size.height
                        let by = vh * yFracs[layerIdx]
                        let shift = -(camX * speeds[layerIdx]).truncatingRemainder(dividingBy: lw)
                        var bx = shift - lw
                        while bx < vw + lw {
                            world.draw(im, in: CGRect(x: bx, y: by, width: lw, height: lh))
                            bx += lw
                        }
                    }
                }
            }

            // 2. Real 24x24 TileMap (uses real dark_t/1..4 in GDL mode, real t/1..5 in normal mode!)
            let c0 = max(0, Int(floor(camX / 24)))
            let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24)))
            let r0 = max(0, Int(floor(camY / 24)))
            let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24)))
            if r0 <= r1 && c0 <= c1 {
                for r in r0...r1 {
                    let rowOff = r * map.w
                    for c in c0...c1 {
                        let v = Int(map.tiles[rowOff + c])
                        if v > 0, let tileIm = cache.tile(tileId: tid, index: v, dark: scene.gdl) {
                            world.draw(tileIm, in: CGRect(x: CGFloat(c * 24) - camX, y: CGFloat(r * 24) - camY, width: 24, height: 24))
                        }
                    }
                }
            }

            // 3. Real Waypoints using real `u/wpt1.png` sprite!
            for wp in scene.waypoints {
                let wx = CGFloat((wp.min_x + wp.max_x) / 2) - camX
                let wy = CGFloat(wp.max_y) - camY
                if let wpt = cache.swiftImage(subdir: "u", name: "wpt1") {
                    let bob = CGFloat(sin(now * 5.0) * 2.5)
                    world.draw(wpt, in: CGRect(x: wx - 14, y: wy - 36 + bob, width: 28, height: 34))
                } else {
                    world.fill(Path(ellipseIn: CGRect(x: wx - 12, y: wy - 28, width: 24, height: 28)), with: .color(Color.cyan.opacity(0.4)))
                }
                drawOutlinedText(context: &world, text: "Chuyển Map", at: CGPoint(x: wx, y: wy - 42), color: Color.cyan, size: 8)
            }

            // 4. Real NPCs (real Vietnamese names + real PartInfo sprites from vMap/nj_part!)
            for npc in scene.npcs {
                drawEntityCharacter(
                    context: &world, x: CGFloat(npc.x) - camX, footY: CGFloat(npc.y) - camY + 2,
                    parts: npc.parts, cacheDir: scene.img_cache,
                    fallbackHead: (npc.tid % 2 == 0) ? 4 : 5, fallbackBody: 1, fallbackLeg: 2,
                    dir: 1, name: npc.name, nameColor: Color(red: 1.0, green: 0.90, blue: 0.40), bob: 0
                )
            }

            // 5. Real Dropped Items (real SmallImage icons + real Vietnamese names!)
            for item in scene.items {
                let ix = CGFloat(item.x) - camX
                let iy = CGFloat(item.y) - camY
                let pulse = CGFloat(sin(now * 6.0) * 2.0)
                if let ic = item.icon, let (im, sz) = cache.smallImageWithSize(ic, cacheDir: scene.img_cache) {
                    let iw = max(14, sz.width)
                    let ih = max(14, sz.height)
                    world.draw(im, in: CGRect(x: ix - iw / 2, y: iy - ih + pulse, width: iw, height: ih))
                } else {
                    world.fill(Path(ellipseIn: CGRect(x: ix - 6, y: iy - 12 + pulse, width: 12, height: 12)), with: .color(Color.yellow))
                }
                drawOutlinedText(context: &world, text: item.name, at: CGPoint(x: ix, y: iy - 18 + pulse), color: Color.yellow, size: 8)
            }

            // 6. Real Alive Mobs / Bosses (real Vietnamese names from vMap!)
            for mob in scene.mobs where mob.hp > 0 && mob.status != 0 {
                let isTarget = (mob.id == scene.target_mob_id)
                drawMob(context: &world, mob: mob, x: CGFloat(mob.x) - camX, footY: CGFloat(mob.y) - camY + 2, now: now, isTarget: isTarget)
            }

            // 7. Real Other Players in Map (real PartInfo sprites!)
            for p in scene.players {
                drawEntityCharacter(
                    context: &world, x: CGFloat(p.x) - camX, footY: CGFloat(p.y) - camY + 2,
                    parts: p.parts, cacheDir: scene.img_cache,
                    fallbackHead: abs(p.head) % 4, fallbackBody: 0, fallbackLeg: 0,
                    dir: p.dir, name: "\(p.name) Lv.\(p.lv)", nameColor: Color(red: 0.65, green: 0.95, blue: 0.40), bob: 0
                )
            }

            // 8. Real MyChar (animated run/jump/attack + real PartInfo sprites!)
            let runBob: CGFloat = scene.me.anim == 1 ? CGFloat(sin(now * 16.0) * 2.2) : (scene.me.anim == 4 ? -2.0 : 0)
            drawEntityCharacter(
                context: &world, x: CGFloat(scene.me.x) - camX, footY: CGFloat(scene.me.y) - camY + 2,
                parts: scene.me.parts, cacheDir: scene.img_cache,
                fallbackHead: abs(scene.me.head) % 4, fallbackBody: 0, fallbackLeg: scene.me.anim == 1 ? Int(now * 10) % 2 : 0,
                dir: scene.me.dir, name: scene.me.name.isEmpty ? scene.user : scene.me.name,
                nameColor: Color(red: 0.45, green: 0.98, blue: 1.0), bob: runBob
            )

            // 9. Skill Effects & Floating Damage
            for fx in scene.effects {
                let fi = abs(fx.kind) % fxRects.count
                let r = fxRects[fi]
                if let im = cache.crop(subdir: "img", sheet: "Big3", rect: r, cacheKey: "fx_\(fi)") {
                    world.opacity = min(1.0, Double(fx.life) / 6.0)
                    world.draw(im, in: CGRect(x: CGFloat(fx.x) - camX - r.width * 0.55, y: CGFloat(fx.y) - camY - r.height * 0.55, width: r.width * 1.1, height: r.height * 1.1))
                    world.opacity = 1.0
                }
            }
            for ft in scene.floats {
                let col: Color = ft.heal ? Color(red: 0.3, green: 0.95, blue: 0.5) : Color(red: 1.0, green: 0.88, blue: 0.25)
                drawOutlinedText(context: &world, text: ft.text, at: CGPoint(x: CGFloat(ft.x) - camX, y: CGFloat(ft.y) - camY), color: col, size: 11)
            }
        }

        // 10. Crisp Real Topbar HUD (`hd/topbar.png`)
        if let topbar = cache.swiftImage(subdir: "hd", name: "topbar") {
            context.draw(topbar, in: CGRect(x: 6, y: 6, width: 141, height: 45))
            if let hr = scene.me.parts?.h, let realHead = cache.smallImage(hr, cacheDir: scene.img_cache) {
                context.draw(realHead, in: CGRect(x: 15, y: 14, width: 22, height: 20))
            } else {
                let hSafe = abs(scene.me.head) % 4
                if let headIm = cache.crop(subdir: "img", sheet: "Big0", rect: headRects[hSafe], cacheKey: "head_\(hSafe)") {
                    context.draw(headIm, in: CGRect(x: 15, y: 14, width: 22, height: 20))
                }
            }
            let hpRatio = max(0, min(1, CGFloat(scene.me.hp) / CGFloat(max(1, scene.me.max_hp))))
            let mpRatio = max(0, min(1, CGFloat(scene.me.mp) / CGFloat(max(1, scene.me.max_mp))))
            context.fill(Path(CGRect(x: 60, y: 14, width: 74.0 * hpRatio, height: 8)), with: .color(Color(red: 0.85, green: 0.15, blue: 0.15)))
            context.fill(Path(CGRect(x: 60, y: 28, width: 52.0 * mpRatio, height: 7)), with: .color(Color(red: 0.15, green: 0.46, blue: 0.98)))
            drawOutlinedText(context: &context, text: "Lv.\(scene.me.lv)", at: CGPoint(x: 26, y: 48), color: Color.yellow, size: 10)
            drawOutlinedText(context: &context, text: "\(scene.me.hp)/\(scene.me.max_hp)", at: CGPoint(x: 97, y: 18), color: Color.white, size: 8)
        }

        // 11. REAL NSO Minimap using actual `t/mini_<tileId>.png` tiles inside `hd/mapborder.png`!
        if let mapBorder = cache.swiftImage(subdir: "hd", name: "mapborder"), let map = mapData {
            let boxW: CGFloat = 76
            let boxH: CGFloat = 48
            let mx = size.width - boxW - 6
            let my: CGFloat = 6
            let inner = CGRect(x: mx + 3, y: my + 3, width: boxW - 6, height: boxH - 6)
            context.fill(Path(inner), with: .color(Color.black.opacity(0.82)))

            // Draw real miniature tiles scaled to fit inner minimap box!
            let cellW = inner.width / CGFloat(max(1, map.w))
            let cellH = inner.height / CGFloat(max(1, map.h))
            let stepC = max(1, map.w / 32)
            let stepR = max(1, map.h / 16)
            var r = 0
            while r < map.h {
                let rowOff = r * map.w
                var c = 0
                while c < map.w {
                    let v = Int(map.tiles[rowOff + c])
                    if v > 0, let mIm = cache.miniTile(tileId: tid, index: v) {
                        let tx = inner.minX + CGFloat(c) * cellW
                        let ty = inner.minY + CGFloat(r) * cellH
                        context.draw(mIm, in: CGRect(x: tx, y: ty, width: max(2, cellW * CGFloat(stepC)), height: max(2, cellH * CGFloat(stepR))))
                    }
                    c += stepC
                }
                r += stepR
            }

            let mapPxW = max(1, CGFloat(map.w * 24))
            let mapPxH = max(1, CGFloat(map.h * 24))
            for wp in scene.waypoints {
                let wx = inner.minX + max(0, min(inner.width - 3, (CGFloat((wp.min_x + wp.max_x) / 2) / mapPxW) * inner.width))
                let wy = inner.minY + max(0, min(inner.height - 3, (CGFloat(wp.max_y) / mapPxH) * inner.height))
                context.fill(Path(CGRect(x: wx, y: wy, width: 3, height: 3)), with: .color(.cyan))
            }
            for m in scene.mobs where m.hp > 0 {
                let dx = inner.minX + max(0, min(inner.width - 2, (CGFloat(m.x) / mapPxW) * inner.width))
                let dy = inner.minY + max(0, min(inner.height - 2, (CGFloat(m.y) / mapPxH) * inner.height))
                context.fill(Path(CGRect(x: dx, y: dy, width: 2.5, height: 2.5)), with: .color(.red))
            }
            let px = inner.minX + max(0, min(inner.width - 4, (CGFloat(scene.me.x) / mapPxW) * inner.width))
            let py = inner.minY + max(0, min(inner.height - 4, (CGFloat(scene.me.y) / mapPxH) * inner.height))
            context.fill(Path(CGRect(x: px, y: py, width: 4, height: 4)), with: .color(.yellow))

            context.draw(mapBorder, in: CGRect(x: mx, y: my, width: boxW, height: boxH))
            drawOutlinedText(context: &context, text: "\(scene.map_name) K\(scene.zone_id)", at: CGPoint(x: size.width - 8, y: my + boxH + 10), color: Color.yellow, size: 10, anchor: .trailing)
            drawOutlinedText(context: &context, text: "\(scene.me.yen) Yên · (\(scene.me.x),\(scene.me.y))", at: CGPoint(x: size.width - 8, y: my + boxH + 22), color: Color.white, size: 9, anchor: .trailing)
        }
    }

    private func drawFlipped(_ context: inout GraphicsContext, image: Image, rect: CGRect, flip: Bool) {
        if !flip {
            context.draw(image, in: rect)
        } else {
            context.drawLayer { (layer: inout GraphicsContext) in
                layer.translateBy(x: rect.origin.x + rect.width, y: rect.origin.y)
                layer.scaleBy(x: -1, y: 1)
                layer.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
            }
        }
    }

    private func drawOutlinedText(context: inout GraphicsContext, text: String, at pt: CGPoint, color: Color, size: CGFloat, anchor: UnitPoint = .center) {
        let shadow = Text(text).font(.system(size: size, weight: .bold)).foregroundColor(.black)
        let main = Text(text).font(.system(size: size, weight: .bold)).foregroundColor(color)
        context.draw(shadow, at: CGPoint(x: pt.x + 1, y: pt.y + 1), anchor: anchor)
        context.draw(shadow, at: CGPoint(x: pt.x - 1, y: pt.y), anchor: anchor)
        context.draw(main, at: pt, anchor: anchor)
    }

    private func drawPartRect(
        _ context: inout GraphicsContext,
        sr: SmallRectModel?,
        cacheDir: String,
        x: CGFloat,
        footY: CGFloat,
        bob: CGFloat,
        flip: Bool
    ) {
        guard let sr = sr, let (im, sz) = NsoAssetCache.shared.smallImageWithSize(sr, cacheDir: cacheDir) else { return }
        let w = max(8, sz.width)
        let h = max(8, sz.height)
        // Exact Class_ln.java / Class_kd.java PartInfo formula (ox, -oy already baked into sr.dx, sr.dy)
        let drawX = flip ? (x - CGFloat(sr.dx) - w) : (x + CGFloat(sr.dx))
        let drawY = footY + CGFloat(sr.dy) + bob
        drawFlipped(&context, image: im, rect: CGRect(x: drawX, y: drawY, width: w, height: h), flip: flip)
    }

    private func drawEntityCharacter(
        context: inout GraphicsContext, x: CGFloat, footY: CGFloat,
        parts: PartSetModel?, cacheDir: String,
        fallbackHead: Int, fallbackBody: Int, fallbackLeg: Int,
        dir: Int, name: String, nameColor: Color, bob: CGFloat
    ) {
        let cache = NsoAssetCache.shared
        let flip = dir < 0
        context.fill(Path(ellipseIn: CGRect(x: x - 11, y: footY - 4, width: 22, height: 6)), with: .color(Color.black.opacity(0.42)))

        // Use REAL server PartInfo (`nj_part` + `nj_image` + exact Class_kd.ea CharInfo offsets!) whenever available!
        if let p = parts, (p.h != nil || p.b != nil || p.l != nil) {
            drawPartRect(&context, sr: p.l, cacheDir: cacheDir, x: x, footY: footY, bob: 0, flip: flip)
            drawPartRect(&context, sr: p.b, cacheDir: cacheDir, x: x, footY: footY, bob: bob * 0.4, flip: flip)
            drawPartRect(&context, sr: p.h, cacheDir: cacheDir, x: x, footY: footY, bob: bob * 0.5, flip: flip)
            drawPartRect(&context, sr: p.w, cacheDir: cacheDir, x: x, footY: footY, bob: bob * 0.4, flip: flip)
        } else {
            let hI = abs(fallbackHead) % headRects.count
            let bI = abs(fallbackBody) % bodyRects.count
            let lI = abs(fallbackLeg) % legRects.count
            let hR = headRects[hI]; let bR = bodyRects[bI]; let lR = legRects[lI]
            if let leg = cache.crop(subdir: "img", sheet: "Big3", rect: lR, cacheKey: "leg_\(lI)") {
                drawFlipped(&context, image: leg, rect: CGRect(x: x - lR.width / 2, y: footY - lR.height, width: lR.width, height: lR.height), flip: flip)
            }
            if let body = cache.crop(subdir: "img", sheet: "Big3", rect: bR, cacheKey: "body_\(bI)") {
                drawFlipped(&context, image: body, rect: CGRect(x: x - bR.width / 2, y: footY - lR.height - bR.height + 4 + bob, width: bR.width, height: bR.height), flip: flip)
            }
            if let head = cache.crop(subdir: "img", sheet: "Big0", rect: hR, cacheKey: "head_\(hI)") {
                drawFlipped(&context, image: head, rect: CGRect(x: x - hR.width / 2, y: footY - lR.height - bR.height - hR.height + 7 + bob, width: hR.width, height: hR.height), flip: flip)
            }
        }
        drawOutlinedText(context: &context, text: name, at: CGPoint(x: x, y: footY - 48 + bob), color: nameColor, size: 10)
    }

    private func drawMob(context: inout GraphicsContext, mob: ViewerMobModel, x: CGFloat, footY: CGFloat, now: TimeInterval, isTarget: Bool) {
        let cache = NsoAssetCache.shared
        let bounce = CGFloat(sin(now * 4.5 + Double(mob.id)) * 1.6)
        let scale: CGFloat = mob.is_boss ? 1.0 : 0.68

        context.fill(Path(ellipseIn: CGRect(x: x - 18 * scale, y: footY - 5, width: 36 * scale, height: 7 * scale)), with: .color(Color.black.opacity(0.4)))
        if mob.tid % 2 == 0 {
            let tIdx = Int(now * 6.0) % del9Tails.count
            let tR = del9Tails[tIdx]
            let bR = CGRect(x: 135, y: 81, width: 28, height: 20)
            let hR = CGRect(x: 103, y: 54, width: 29, height: 28)
            if let tail = cache.crop(subdir: "del", sheet: "9", rect: tR, cacheKey: "d9t_\(tIdx)") {
                context.draw(tail, in: CGRect(x: x + 2 * scale, y: footY - (tR.height + 6) * scale + bounce, width: tR.width * scale, height: tR.height * scale))
            }
            if let body = cache.crop(subdir: "del", sheet: "9", rect: bR, cacheKey: "d9b") {
                context.draw(body, in: CGRect(x: x - 16 * scale, y: footY - bR.height * scale + bounce, width: bR.width * scale, height: bR.height * scale))
            }
            if let head = cache.crop(subdir: "del", sheet: "9", rect: hR, cacheKey: "d9hi") {
                context.draw(head, in: CGRect(x: x - 34 * scale, y: footY - (bR.height + hR.height - 12) * scale + bounce, width: hR.width * scale, height: hR.height * scale))
            }
        } else {
            let tIdx = Int(now * 6.0) % del5Tails.count
            let tR = del5Tails[tIdx]
            let bR = CGRect(x: 99, y: 0, width: 42, height: 37)
            let hR = CGRect(x: 85, y: 78, width: 28, height: 26)
            if let tail = cache.crop(subdir: "del", sheet: "5", rect: tR, cacheKey: "d5t_\(tIdx)") {
                context.draw(tail, in: CGRect(x: x + 10 * scale, y: footY - (tR.height + 8) * scale + bounce, width: tR.width * scale, height: tR.height * scale))
            }
            if let body = cache.crop(subdir: "del", sheet: "5", rect: bR, cacheKey: "d5b") {
                context.draw(body, in: CGRect(x: x - 20 * scale, y: footY - bR.height * scale + bounce, width: bR.width * scale, height: bR.height * scale))
            }
            if let head = cache.crop(subdir: "del", sheet: "5", rect: hR, cacheKey: "d5hi") {
                context.draw(head, in: CGRect(x: x - 36 * scale, y: footY - (bR.height + 6) * scale + bounce, width: hR.width * scale, height: hR.height * scale))
            }
        }

        let topY = footY - 56 * scale
        drawOutlinedText(context: &context, text: "\(mob.name) Lv.\(mob.lv)", at: CGPoint(x: x, y: topY - 8), color: mob.is_boss ? Color.orange : Color.white, size: 9)
        let hpRatio = max(0, min(1, CGFloat(mob.hp) / CGFloat(max(1, mob.max_hp))))
        context.fill(Path(CGRect(x: x - 22, y: topY - 2, width: 44, height: 5)), with: .color(.black))
        context.fill(Path(CGRect(x: x - 21, y: topY - 1, width: 42 * hpRatio, height: 3)), with: .color(.red))

        if isTarget, let focusIm = cache.swiftImage(subdir: "hd", name: "focus") {
            let arrowBob = CGFloat(sin(now * 8.0) * 3.0)
            context.draw(focusIm, in: CGRect(x: x - 9, y: topY - 28 + arrowBob, width: 18, height: 18))
        }
    }

    // MARK: - Real In-Game Bag Sheet (with Real Vietnamese Names & Big0..4 Icons!) & Zone Sheet

    private var bagSheet: some View {
        NavigationView {
            List {
                let items = bridge.viewerScene?.bag ?? []
                let cacheDir = bridge.viewerScene?.img_cache ?? ""
                if items.isEmpty {
                    Text("Túi đồ đang trống hoặc chưa nhận dữ liệu từ server.").foregroundColor(.secondary)
                } else {
                    ForEach(items) { item in
                        HStack(spacing: 10) {
                            if let ic = item.icon, let ui = NsoAssetCache.shared.smallUIImage(ic, cacheDir: cacheDir) {
                                Image(uiImage: ui).interpolation(.none).resizable().scaledToFit().frame(width: 28, height: 28)
                            } else {
                                Image(systemName: "shippingbox.fill").foregroundColor(.orange).frame(width: 28, height: 28)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.subheadline.bold())
                                Text("Ô #\(item.idx) · SL: \(item.qty)\(item.lock ? " · Khóa" : "")")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Dùng") {
                                bridge.viewerControl("use_item", arg: Int32(item.idx))
                            }
                            .buttonStyle(.borderedProminent)
                            .font(.caption.bold())
                        }
                    }
                }
            }
            .navigationTitle("Hành trang thật")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { showBagSheet = false } }
            }
        }
    }

    private var zoneSheet: some View {
        NavigationView {
            List {
                let zones = bridge.viewerScene?.zones ?? []
                if zones.isEmpty {
                    ForEach(0..<15, id: \.self) { z in
                        Button("Chuyển sang Khu \(z)") {
                            bridge.viewerControl("change_zone", arg: Int32(z))
                            showZoneSheet = false
                        }
                    }
                } else {
                    ForEach(zones) { z in
                        Button {
                            bridge.viewerControl("change_zone", arg: Int32(z.id))
                            showZoneSheet = false
                        } label: {
                            HStack {
                                Text("Khu \(z.id)").font(.subheadline.bold())
                                Spacer()
                                Text("\(z.players)/\(z.max) người").font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chọn Khu")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { showZoneSheet = false } }
            }
        }
    }
}
