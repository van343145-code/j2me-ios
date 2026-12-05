import SwiftUI
import UIKit

// MARK: - Complete NSOVTIDOL.jar Asset Cache (All 334 real maps, bg, sun/clouds, tiles, animated water/waterfall, mini-tiles, Big0..4, HD, del, u, dark_t + dynamic server PNGs)

final class NsoAssetCache {
    static let shared = NsoAssetCache()
    private var uiImages: [String: UIImage] = [:]
    private var croppedUIImages: [String: UIImage] = [:]
    private var slicedImages: [String: Image] = [:]
    private var mobImages: [String: (Image, CGSize)] = [:]
    private var mobMissTicks: [String: TimeInterval] = [:]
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

    /// Loads REAL server-downloaded Mob PNG frames from `cache/mob/<tid>_<frame>.png` (from -28/-108)!
    func mobFrame(tid: Int, frame: Int, mobCacheDir: String, now: TimeInterval) -> (Image, CGSize)? {
        guard tid >= 0, !mobCacheDir.isEmpty else { return nil }
        let fIdx = max(0, frame)
        let key = "mob_\(tid)_\(fIdx)"
        if let cached = mobImages[key] { return cached }
        if let lastMiss = mobMissTicks[key], (now - lastMiss) < 1.2 {
            // Try frame 0 fallback if this higher frame doesn't exist
            if fIdx > 0, let f0 = mobImages["mob_\(tid)_0"] { return f0 }
            return nil
        }
        let path = "\(mobCacheDir)/\(tid)_\(fIdx).png"
        if let ui = UIImage(contentsOfFile: path), let cg = ui.cgImage, cg.width > 0, cg.height > 0 {
            let entry = (Image(decorative: cg, scale: 1.0).interpolation(.none), CGSize(width: cg.width, height: cg.height))
            mobImages[key] = entry
            mobMissTicks.removeValue(forKey: key)
            return entry
        }
        mobMissTicks[key] = now
        if fIdx > 0 {
            return mobFrame(tid: tid, frame: 0, mobCacheDir: mobCacheDir, now: now)
        }
        return nil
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

    /// Animated 24x24 water/waterfall slice from `t/wtf.png`, `t/twtf.png`, `t/wts.png`, `t/wts1.png`.
    func waterFrame(sheet: String, frame: Int) -> Image? {
        let f = max(0, frame)
        let key = "wf_\(sheet)_\(f)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(subdir: "t", name: sheet)?.cgImage else { return nil }
        let y = f * 24
        guard y + 24 <= cg.height else { return nil }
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

// MARK: - Exact NSO Class_cn & Class_ab Background Layer, Sky, Sun, Cloud & Water Tables

private enum NsoBgTables {
    // Exact Class_cn.d[bgId][0..3] decoded directly from NSOVTIDOL's Class_cn.java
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

    // Exact Class_cn.i[bgId] RGB sky colors decoded directly from NSOVTIDOL's Class_cn.java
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

    // Exact Class_is.java water / waterfall / tree tile classifiers
    static func isWaterfall(tileId: Int, v: Int) -> Bool {
        switch tileId {
        case 1, 2: return v == 17
        case 3: return v == 23
        case 5: return v == 10 || v == 11
        default: return false
        }
    }

    static func isTopfall(tileId: Int, v: Int) -> Bool {
        switch tileId {
        case 1, 2: return v == 18
        case 3: return v == 24
        default: return false
        }
    }

    static func isWaterflow(tileId: Int, v: Int) -> Bool {
        switch tileId {
        case 1: return v == 19
        case 2: return v == 19 || v == 134
        case 3: return v == 25
        case 4: return v == 76 || v == 77
        case 5: return v == 12 || v == 13
        default: return false
        }
    }

    static func isUndergroundWater(tileId: Int, v: Int) -> Bool {
        switch tileId {
        case 1, 2: return v == 35
        case 3: return v == 34
        default: return false
        }
    }

    static func isOutsideOverlay(tileId: Int, v: Int) -> Bool {
        (tileId == 1 || tileId == 2) && (v == 32 || v == 33 || v == 34)
    }

    static func isTreeParallax(tileId: Int, v: Int) -> Bool {
        switch tileId {
        case 1: return (v >= 8 && v <= 10) || (v >= 12 && v <= 14) || v == 30
        case 2: return (v >= 8 && v <= 10) || (v >= 12 && v <= 14) || v == 30 || v == 135
        default: return false
        }
    }
}

// MARK: - Authentic NSO Brown-Gold Wooden UI Styling

private enum NsoTheme {
    static let woodBg = Color(red: 0.34, green: 0.16, blue: 0.04)
    static let woodDark = Color(red: 0.21, green: 0.09, blue: 0.02)
    static let goldBorder = Color(red: 0.95, green: 0.82, blue: 0.50)
    static let goldText = Color(red: 1.0, green: 0.87, blue: 0.35)
    static let creamText = Color(red: 0.98, green: 0.93, blue: 0.80)
}

// MARK: - Fullscreen 100% Authentic Ninja School Online GameViewScreen

struct GameViewScreen: View {
    @ObservedObject var bridge: CoreBridge

    @State private var joystickOffset: CGSize = .zero
    @State private var lastSentDir: Int8 = 0
    @State private var analogDidJump: Bool = false
    @State private var analogDidDown: Bool = false
    @State private var isAttackPressed: Bool = false
    @State private var isJumpPressed: Bool = false
    @State private var isDownPressed: Bool = false
    @State private var isFocusPressed: Bool = false
    @State private var zoomMode: Int = 1 // 0=Xa, 1=Chuẩn NSO, 2=Gần
    @State private var showGameMenu = false
    @State private var showBagSheet = false
    @State private var showZoneSheet = false
    @State private var showPreviewMapPicker = false
    @State private var previewMapId: Int = 10
    @State private var showChatBar = false
    @State private var chatDraft = ""

    // 100% pixel-grid-verified clean fallback sprite crops from Big0.png & Big3.png (ZERO clipping artifacts!)
    private let headRects: [CGRect] = [
        CGRect(x: 31,  y: 38,  width: 18, height: 20), // Spiky blue ninja
        CGRect(x: 30,  y: 80,  width: 19, height: 20), // Red headband ninja
        CGRect(x: 32,  y: 0,   width: 16, height: 18), // Female ninja
        CGRect(x: 31,  y: 100, width: 18, height: 20), // Red headband ninja 2
        CGRect(x: 236, y: 58,  width: 20, height: 22), // Master NPC
        CGRect(x: 234, y: 191, width: 22, height: 25)  // Straw-hat NPC
    ]
    private let bodyRects: [CGRect] = [
        CGRect(x: 145, y: 8,  width: 15, height: 11), // Dark-blue ninja top
        CGRect(x: 167, y: 30, width: 16, height: 11)  // Red/orange ninja top
    ]
    private let legRects: [CGRect] = [
        CGRect(x: 144, y: 18, width: 16, height: 10), // Standing ninja legs
        CGRect(x: 161, y: 19, width: 22, height: 10), // Running stride 1
        CGRect(x: 167, y: 41, width: 18, height: 9)   // Running stride 2
    ]
    private let fxRects: [CGRect] = [
        CGRect(x: 80,  y: 95,  width: 28, height: 24), // Fire burst
        CGRect(x: 114, y: 132, width: 26, height: 24), // Golden blast
        CGRect(x: 145, y: 30,  width: 21, height: 20), // Ice burst
        CGRect(x: 217, y: 95,  width: 22, height: 22), // Chakra orb
        CGRect(x: 161, y: 80,  width: 24, height: 22)  // Crystal spikes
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

        ZStack {
            Color.black.ignoresSafeArea()

            if let s = scene {
                if s.phase == "IN_GAME" || s.preview {
                    inGameViewport(scene: s, accounts: allAccs)
                } else if s.phase == "CHAR_SELECT" {
                    charSelectScreen(scene: s, accounts: allAccs)
                } else {
                    connectionStatusScreen(scene: s, accounts: allAccs)
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView().tint(NsoTheme.goldText)
                    Text("Đang gắn kết vào phiên game...")
                        .font(.caption.bold())
                        .foregroundColor(NsoTheme.creamText)
                    Button("Quay lại QLTK") { bridge.closeViewer() }
                        .font(.caption.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(NsoTheme.woodBg)
                        .foregroundColor(NsoTheme.goldText)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                        .cornerRadius(6)
                }
            }
        }
        .statusBar(hidden: true)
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

    // MARK: - Authentic NSO Login / Connection Status Screen (with Live Server Alerts & Offline 161-Map Explorer)

    private func connectionStatusScreen(scene: ViewerSceneModel, accounts: [AccountItemModel]) -> some View {
        ZStack {
            // Real Kojin background behind login/connecting screen just like real Ninja School Online!
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
                Canvas { ctx, sz in
                    drawNsoParallaxBackground(context: &ctx, vw: sz.width / 1.5, vh: sz.height / 1.5, camX: CGFloat(tl.date.timeIntervalSince1970 * 14.0), bgId: 0, now: tl.date.timeIntervalSince1970, gdl: false, scale: 1.5)
                }
            }
            .ignoresSafeArea()
            .overlay(Color.black.opacity(0.45).ignoresSafeArea())

            VStack(spacing: 12) {
                // Top quick switch & back pill
                HStack {
                    if accounts.count > 1 {
                        Button { stepAccount(delta: -1, accounts: accounts, currentId: scene.account_id) } label: {
                            Image(systemName: "chevron.left").font(.caption.bold()).foregroundColor(NsoTheme.goldText)
                        }
                        .padding(8)
                        .background(NsoTheme.woodDark.opacity(0.9))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                        .cornerRadius(6)
                    }
                    Spacer()
                    Button { bridge.closeViewer() } label: {
                        Text("← QLTK")
                            .font(.caption.bold())
                            .foregroundColor(NsoTheme.goldText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(NsoTheme.woodDark.opacity(0.92))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                            .cornerRadius(6)
                    }
                    if accounts.count > 1 {
                        Spacer()
                        Button { stepAccount(delta: 1, accounts: accounts, currentId: scene.account_id) } label: {
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundColor(NsoTheme.goldText)
                        }
                        .padding(8)
                        .background(NsoTheme.woodDark.opacity(0.9))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                        .cornerRadius(6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()

                // Authentic NSO Wooden Frame Dialog
                VStack(spacing: 10) {
                    Text("NSOVTIDOL · \(scene.user)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(NsoTheme.goldText)
                        .lineLimit(1)

                    Text("\(scene.server_name) · Giao thức v\(scene.ver)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(NsoTheme.creamText)

                    HStack(spacing: 8) {
                        Circle()
                            .fill(scene.phase == "ERROR" ? Color.red : (scene.phase == "OFFLINE" ? Color.gray : Color.green))
                            .frame(width: 9, height: 9)
                        Text(scene.phase)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(NsoTheme.creamText)
                        if scene.ping >= 0 {
                            Text("· \(scene.ping)ms · RX \(scene.rx) / TX \(scene.tx)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.yellow)
                        }
                    }

                    Text(scene.status)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(NsoTheme.woodDark)
                        .cornerRadius(6)

                    HStack(spacing: 10) {
                        Button {
                            bridge.startAccount(scene.account_id)
                        } label: {
                            Text(scene.phase == "OFFLINE" || scene.phase == "ERROR" ? "Đăng nhập Server thật" : "Kết nối lại")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(Color(red: 0.14, green: 0.56, blue: 0.22))
                                .foregroundColor(.white)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                                .cornerRadius(6)
                        }

                        if scene.phase != "OFFLINE" {
                            Button {
                                bridge.stopAccount(scene.account_id)
                            } label: {
                                Text("Dừng")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                                    .background(Color(red: 0.65, green: 0.14, blue: 0.12))
                                    .foregroundColor(.white)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                                    .cornerRadius(6)
                            }
                        }
                    }

                    Button {
                        bridge.enterMapPreview(mapId: UInt16(scene.map_id))
                    } label: {
                        Label("Vào thử giao diện & 161 Map thật (Offline)", systemImage: "map.fill")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color(red: 0.12, green: 0.36, blue: 0.56))
                            .foregroundColor(.white)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                            .cornerRadius(6)
                    }

                    if !scene.logs.isEmpty {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(scene.logs.suffix(12).enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(Color(red: 0.72, green: 0.98, blue: 0.65))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 135)
                        .background(Color.black.opacity(0.65))
                        .cornerRadius(6)
                    }
                }
                .padding(16)
                .background(NsoTheme.woodBg.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(NsoTheme.goldBorder, lineWidth: 2))
                .cornerRadius(10)
                .frame(maxWidth: 460)
                .padding(.horizontal, 16)

                Spacer()
            }
        }
    }

    // MARK: - Authentic NSO Wooden Character Select Screen

    private func charSelectScreen(scene: ViewerSceneModel, accounts: [AccountItemModel]) -> some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
                Canvas { ctx, sz in
                    drawNsoParallaxBackground(context: &ctx, vw: sz.width / 1.5, vh: sz.height / 1.5, camX: CGFloat(tl.date.timeIntervalSince1970 * 10.0), bgId: 0, now: tl.date.timeIntervalSince1970, gdl: false, scale: 1.5)
                }
            }
            .ignoresSafeArea()
            .overlay(Color.black.opacity(0.4).ignoresSafeArea())

            VStack(spacing: 14) {
                HStack {
                    Text("CHỌN NHÂN VẬT · \(scene.user)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(NsoTheme.goldText)
                    Spacer()
                    Button("← QLTK") { bridge.closeViewer() }
                        .font(.caption.bold())
                        .foregroundColor(NsoTheme.goldText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(NsoTheme.woodDark)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                        .cornerRadius(6)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Spacer()

                if scene.char_slots.isEmpty {
                    Text("Tài khoản chưa tạo nhân vật nào trên máy chủ này.")
                        .font(.subheadline.bold())
                        .foregroundColor(NsoTheme.creamText)
                        .padding(18)
                        .background(NsoTheme.woodBg.opacity(0.94))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(NsoTheme.goldBorder, lineWidth: 2))
                        .cornerRadius(10)
                } else {
                    HStack(spacing: 12) {
                        ForEach(scene.char_slots) { slot in
                            Button {
                                bridge.viewerSelectChar(slot.name)
                            } label: {
                                VStack(spacing: 6) {
                                    let hIdx = abs(slot.head) % headRects.count
                                    if let headUi = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big0", rect: headRects[hIdx], cacheKey: "cs_h_\(hIdx)") {
                                        Image(uiImage: headUi).interpolation(.none).resizable().scaledToFit().frame(width: 42, height: 42)
                                    }
                                    Text(slot.name)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(NsoTheme.goldText)
                                        .lineLimit(1)
                                    Text("Lv.\(slot.lv)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                    Text(slot.sect.isEmpty ? "Chưa nhập học" : slot.sect)
                                        .font(.system(size: 10))
                                        .foregroundColor(NsoTheme.creamText)
                                        .lineLimit(1)
                                    Text("VÀO GAME")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(Color(red: 0.14, green: 0.56, blue: 0.22))
                                        .foregroundColor(.white)
                                        .cornerRadius(4)
                                }
                                .padding(12)
                                .frame(minWidth: 110, maxWidth: 145)
                                .background(NsoTheme.woodBg.opacity(0.95))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(NsoTheme.goldBorder, lineWidth: 2))
                                .cornerRadius(10)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
                Spacer()
            }
        }
    }

    // MARK: - 100% Authentic Full-Bleed Real NSO In-Game Viewport + Real HD HUD Controls

    private func inGameViewport(scene: ViewerSceneModel, accounts: [AccountItemModel]) -> some View {
        GeometryReader { geo in
            let safeTop = max(6, geo.safeAreaInsets.top)
            let safeBottom = max(8, geo.safeAreaInsets.bottom)
            let safeLeft = max(4, geo.safeAreaInsets.leading)
            let safeRight = max(6, geo.safeAreaInsets.trailing)
            let isPortrait = geo.size.height > geo.size.width
            let analogD: CGFloat = isPortrait ? 68 : 78
            let knobD: CGFloat = isPortrait ? 30 : 34
            let skillD: CGFloat = isPortrait ? 27 : 32
            let bigD: CGFloat = isPortrait ? 50 : 58

            ZStack {
                // 1. 60 FPS Smooth Velocity-Interpolated Authentic NSO World Canvas (exact tap == canvas coordinate space!)
                GeometryReader { canvasGeo in
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        Canvas { context, size in
                            renderWorld(
                                context: &context,
                                size: size,
                                now: timeline.date.timeIntervalSince1970,
                                scene: scene,
                                safeTop: safeTop,
                                safeLeft: safeLeft,
                                safeRight: safeRight
                            )
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { val in
                                let dx = abs(val.translation.width)
                                let dy = abs(val.translation.height)
                                if dx < 16 && dy < 16 {
                                    handleWorldTap(at: val.location, viewSize: canvasGeo.size, scene: scene)
                                }
                            }
                    )
                }
                .ignoresSafeArea()

                // 2. Authentic Top Overlay: Left hd/menu button + Slim Center Nick/QLTK Switcher Pill
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 6) {
                        // Authentic NSO Menu Button (`hd/menu.png`) positioned below Topbar
                        VStack(alignment: .leading, spacing: 4) {
                            Spacer().frame(height: 50)
                            Button {
                                showGameMenu.toggle()
                            } label: {
                                if let img = NsoAssetCache.shared.uiImage(subdir: "hd", name: "menu") {
                                    Image(uiImage: img).interpolation(.none).resizable().frame(width: 30, height: 30)
                                } else {
                                    Image(systemName: "line.3.horizontal").foregroundColor(NsoTheme.goldText).frame(width: 30, height: 30)
                                }
                            }
                        }
                        .padding(.leading, 8)

                        Spacer(minLength: 4)

                        // Ultra-compact Floating QLTK Strip (stays clean between Topbar and Minimap!)
                        HStack(spacing: 5) {
                            if accounts.count > 1 {
                                Button {
                                    stepAccount(delta: -1, accounts: accounts, currentId: scene.account_id)
                                } label: {
                                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold)).foregroundColor(NsoTheme.goldText)
                                }
                            }
                            if scene.preview {
                                Button("Map #\(scene.map_id)") {
                                    previewMapId = scene.map_id
                                    showPreviewMapPicker = true
                                }
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.cyan)
                            } else {
                                Button(scene.auto ? "AUTO" : "TAY") {
                                    bridge.toggleAuto(scene.account_id)
                                    bridge.refreshViewer()
                                }
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(scene.auto ? Color.green : Color.orange)
                            }
                            if accounts.count > 1 {
                                Button {
                                    stepAccount(delta: 1, accounts: accounts, currentId: scene.account_id)
                                } label: {
                                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundColor(NsoTheme.goldText)
                                }
                            }
                            Divider().frame(height: 12).background(NsoTheme.goldBorder.opacity(0.6))
                            Button("QLTK") {
                                bridge.closeViewer()
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.40))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(NsoTheme.woodDark.opacity(0.84))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder.opacity(0.85), lineWidth: 1))
                        .cornerRadius(6)
                        .padding(.top, 6)

                        Spacer(minLength: 4)

                        // Invisible spacer for top-right minimap area (tap minimap to open Zone or Map Picker!)
                        Color.clear
                            .frame(width: 88, height: 64)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if scene.preview {
                                    previewMapId = scene.map_id
                                    showPreviewMapPicker = true
                                } else {
                                    bridge.viewerControl("zones")
                                    showZoneSheet = true
                                }
                            }
                    }
                    .padding(.top, max(0, safeTop - 4))

                    Spacer()
                }

                // 3. Authentic NSOVTIDOL Wooden In-Game Auto/Mod Menu (`hd/menu.png`)
                if showGameMenu {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("NSOVTIDOL · \(scene.me.name.isEmpty ? scene.user : scene.me.name)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(NsoTheme.goldText)
                                .lineLimit(1)
                            Spacer()
                            Button("✕") { showGameMenu = false }
                                .font(.caption.bold())
                                .foregroundColor(.white)
                        }
                        Divider().background(NsoTheme.goldBorder.opacity(0.5))

                        // Real NSOVTIDOL Auto/Mod Flag Toggles (wired directly to account GameplayConfig!)
                        if !scene.preview {
                            HStack(spacing: 5) {
                                nsoFlagChip("Tàn sát", bit: 0, flags: scene.cfg_flags)
                                nsoFlagChip("Auto HP", bit: 1, flags: scene.cfg_flags)
                                nsoFlagChip("Auto MP", bit: 2, flags: scene.cfg_flags)
                            }
                            HStack(spacing: 5) {
                                nsoFlagChip("Nhặt đồ", bit: 3, flags: scene.cfg_flags)
                                nsoFlagChip("Goback", bit: 6, flags: scene.cfg_flags)
                                nsoFlagChip("Hồi sinh", bit: 7, flags: scene.cfg_flags)
                            }
                            Divider().background(NsoTheme.goldBorder.opacity(0.35))
                        }

                        HStack(spacing: 6) {
                            nsoMenuBtn("Hành trang") { showGameMenu = false; showBagSheet = true }
                            if scene.preview {
                                nsoMenuBtn("Đổi Map") {
                                    showGameMenu = false
                                    previewMapId = scene.map_id
                                    showPreviewMapPicker = true
                                }
                            } else {
                                nsoMenuBtn("Khu (\(scene.zone_id))") {
                                    showGameMenu = false
                                    bridge.viewerControl("zones")
                                    showZoneSheet = true
                                }
                            }
                        }
                        HStack(spacing: 6) {
                            nsoMenuBtn(scene.gdl ? "GDL: BẬT" : "GDL: TẮT") {
                                bridge.viewerControl("toggle_gdl")
                            }
                            let zLabel = zoomMode == 0 ? "Góc nhìn: Xa" : (zoomMode == 1 ? "Góc nhìn: Chuẩn" : "Góc nhìn: Gần")
                            nsoMenuBtn(zLabel) {
                                zoomMode = (zoomMode + 1) % 3
                            }
                        }
                        HStack(spacing: 6) {
                            if scene.preview {
                                nsoMenuBtn("Vào Online thật") {
                                    showGameMenu = false
                                    bridge.viewerControl("exit_preview")
                                    bridge.startAccount(scene.account_id)
                                }
                            } else {
                                nsoMenuBtn(scene.auto ? "Auto Tổng: BẬT" : "Auto Tổng: TẮT") {
                                    bridge.toggleAuto(scene.account_id)
                                    bridge.refreshViewer()
                                }
                            }
                            nsoMenuBtn("Thoát về QLTK", isDanger: true) {
                                showGameMenu = false
                                bridge.closeViewer()
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: 295)
                    .background(NsoTheme.woodBg.opacity(0.96))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(NsoTheme.goldBorder, lineWidth: 2))
                    .cornerRadius(8)
                    .shadow(radius: 10)
                }

                // 4. Authentic NSO Wooden NPC Dialog Overlay
                if let dlg = scene.npc_dialog {
                    VStack(spacing: 8) {
                        HStack {
                            Text(dlg.title).font(.caption.bold()).foregroundColor(NsoTheme.goldText)
                            Spacer()
                            Button("✕") { bridge.viewerControl("close_dialog") }
                                .font(.caption.bold()).foregroundColor(.white)
                        }
                        Text(dlg.text)
                            .font(.caption)
                            .foregroundColor(NsoTheme.creamText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !dlg.options.isEmpty {
                            ScrollView {
                                VStack(spacing: 5) {
                                    ForEach(Array(dlg.options.enumerated()), id: \.offset) { idx, opt in
                                        Button {
                                            bridge.viewerControl("npc_choice", arg: Int32(idx))
                                        } label: {
                                            Text("\(idx + 1). \(opt)")
                                                .font(.caption.bold())
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(8)
                                                .background(NsoTheme.woodDark)
                                                .foregroundColor(NsoTheme.goldText)
                                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(NsoTheme.goldBorder.opacity(0.7), lineWidth: 1))
                                                .cornerRadius(5)
                                        }
                                    }
                                }
                            }
                            .frame(maxHeight: 150)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: 340)
                    .background(NsoTheme.woodBg.opacity(0.96))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(NsoTheme.goldBorder, lineWidth: 2))
                    .cornerRadius(8)
                }

                // 5. Authentic NSO Dead / Revive Banner
                if !scene.preview && scene.me.hp <= 0 {
                    VStack(spacing: 10) {
                        Text("NHÂN VẬT ĐÃ TỬ NẠN").font(.headline).foregroundColor(Color(red: 1.0, green: 0.35, blue: 0.3))
                        HStack(spacing: 10) {
                            nsoMenuBtn("Về làng") { bridge.viewerControl("revive_town") }
                            nsoMenuBtn("Hồi sinh tại chỗ") { bridge.viewerControl("revive_here") }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: 280)
                    .background(NsoTheme.woodBg.opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(NsoTheme.goldBorder, lineWidth: 2))
                    .cornerRadius(8)
                }

                // 6. Authentic Class_lw.java Real HD Touch Controls (Analog + HP/MP/Chat + Jump/Down/Focus + 5 Skills + Big Attack)
                VStack(spacing: 4) {
                    Spacer()

                    if let lastChat = scene.chat.last {
                        Text(lastChat)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.55))
                            .cornerRadius(5)
                    }

                    if showChatBar {
                        HStack(spacing: 6) {
                            TextField("Chat trong map...", text: $chatDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            Button("Gửi") {
                                bridge.viewerSendChat(chatDraft)
                                chatDraft = ""
                                showChatBar = false
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(NsoTheme.woodBg)
                            .foregroundColor(NsoTheme.goldText)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoTheme.goldBorder, lineWidth: 1))
                            .cornerRadius(6)
                        }
                        .padding(.horizontal, 12)
                    }

                    HStack(alignment: .bottom, spacing: 5) {
                        // BOTTOM-LEFT: Real hd/analog1 + hd/analog2 + Real HP/MP Potion & Chat Buttons
                        HStack(alignment: .bottom, spacing: 5) {
                            ZStack {
                                if let base = NsoAssetCache.shared.uiImage(subdir: "hd", name: "analog1") {
                                    Image(uiImage: base).interpolation(.none).resizable().frame(width: analogD, height: analogD).opacity(0.86)
                                }
                                if let knob = NsoAssetCache.shared.uiImage(subdir: "hd", name: "analog2") {
                                    Image(uiImage: knob).interpolation(.none).resizable().frame(width: knobD, height: knobD + 2).offset(joystickOffset)
                                }
                            }
                            .frame(width: analogD + 4, height: analogD + 4)
                            .contentShape(Circle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let half = (analogD + 4) * 0.5
                                        let lim = analogD * 0.35
                                        let dx = max(-lim, min(lim, val.location.x - half))
                                        let dy = max(-lim, min(lim, val.location.y - half))
                                        joystickOffset = CGSize(width: dx, height: dy)
                                        let dir: Int8 = dx < -7 ? -1 : (dx > 7 ? 1 : 0)
                                        let upNow = dy < -14
                                        let downNow = dy > 15
                                        let triggerJump = upNow && !analogDidJump
                                        let triggerDown = downNow && !analogDidDown
                                        if !upNow { analogDidJump = false }
                                        if !downNow { analogDidDown = false }
                                        if triggerJump { analogDidJump = true }
                                        if triggerDown { analogDidDown = true }
                                        if dir != lastSentDir || triggerJump || triggerDown {
                                            lastSentDir = dir
                                            bridge.setInput(dir: dir, jump: triggerJump, down: triggerDown)
                                        }
                                    }
                                    .onEnded { _ in
                                        joystickOffset = .zero
                                        lastSentDir = 0
                                        analogDidJump = false
                                        analogDidDown = false
                                        bridge.setInput(dir: 0, jump: false, down: false)
                                    }
                            )

                            VStack(spacing: 5) {
                                // Real `hd/button.png` + `hd/hpp.png` & `hd/mpp.png` potions (Class_lw lines 5522-5535!)
                                if !scene.preview {
                                    HStack(spacing: 4) {
                                        Button { bridge.viewerControl("use_hp_pot") } label: {
                                            nsoRoundHudIcon(iconName: "hpp", badge: scene.me.hp_pots > 0 ? "\(scene.me.hp_pots)" : nil, pressed: false)
                                        }
                                        Button { bridge.viewerControl("use_mp_pot") } label: {
                                            nsoRoundHudIcon(iconName: "mpp", badge: scene.me.mp_pots > 0 ? "\(scene.me.mp_pots)" : nil, pressed: false)
                                        }
                                    }
                                }
                                HStack(spacing: 4) {
                                    if !scene.preview {
                                        Button { showChatBar.toggle() } label: {
                                            if let img = NsoAssetCache.shared.uiImage(subdir: "hd", name: "chat") {
                                                Image(uiImage: img).interpolation(.none).resizable().frame(width: 28, height: 28)
                                            }
                                        }
                                    }
                                    if !scene.waypoints.isEmpty {
                                        Button { bridge.viewerControl("waypoint") } label: {
                                            Text("Qua Map")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 4)
                                                .background(NsoTheme.woodBg.opacity(0.9))
                                                .foregroundColor(.cyan)
                                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.cyan, lineWidth: 1))
                                                .cornerRadius(5)
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, 2)
                        }

                        Spacer(minLength: 2)

                        // BOTTOM-RIGHT: Real Jump/Khinh Công (`hd/arrow` Up), Drop Down (`hd/arrow` Down), Focus (`hd/focus`), 5 Skills (`hd/skill`), Big Attack (`hd/btnlBig0/1`)
                        VStack(alignment: .trailing, spacing: 5) {
                            HStack(spacing: 5) {
                                // Dedicated Drop-Down Button (for bridges/roofs!)
                                nsoArrowButton(angleDeg: 90, pressed: $isDownPressed) {
                                    bridge.setInput(dir: lastSentDir, jump: false, down: true)
                                }
                                // Dedicated Jump & Double-Jump (Khinh Công!) Button
                                nsoArrowButton(angleDeg: -90, pressed: $isJumpPressed) {
                                    bridge.setInput(dir: lastSentDir, jump: true, down: false)
                                }
                                // Real Target Focus Button (`hd/button` + `hd/focus`)
                                Button {
                                    isFocusPressed = true
                                    bridge.viewerControl("focus")
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { isFocusPressed = false }
                                } label: {
                                    nsoRoundHudIcon(iconName: "focus", badge: nil, pressed: isFocusPressed)
                                }
                            }

                            HStack(alignment: .bottom, spacing: isPortrait ? 3 : 4) {
                                ForEach(0..<5, id: \.self) { idx in
                                    Button {
                                        bridge.viewerControl("skill", arg: Int32(idx))
                                    } label: {
                                        ZStack {
                                            if let slot = NsoAssetCache.shared.uiImage(subdir: "hd", name: "skill") {
                                                Image(uiImage: slot).interpolation(.none).resizable().frame(width: skillD, height: skillD)
                                            }
                                            if idx < scene.skills.count, let sr = scene.skills[idx].icon,
                                               let realIcon = NsoAssetCache.shared.smallUIImage(sr, cacheDir: scene.img_cache) {
                                                Image(uiImage: realIcon).interpolation(.none).resizable().frame(width: skillD - 9, height: skillD - 9)
                                            } else if let fallback = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big4", rect: skillIconRects[idx], cacheKey: "sk_\(idx)") {
                                                Image(uiImage: fallback).interpolation(.none).resizable().frame(width: skillD - 9, height: skillD - 9)
                                            }
                                        }
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 3)
                                                .stroke(scene.me.sel_skill == idx ? Color.red : Color.clear, lineWidth: 1.5)
                                        )
                                    }
                                }

                                // Real Big Attack Button (`hd/btnlBig0` <-> `hd/btnlBig1`)
                                Button {
                                    isAttackPressed = true
                                    bridge.viewerControl("skill", arg: Int32(scene.me.sel_skill))
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { isAttackPressed = false }
                                } label: {
                                    ZStack {
                                        let bName = isAttackPressed ? "btnlBig1" : "btnlBig0"
                                        if let big = NsoAssetCache.shared.uiImage(subdir: "hd", name: bName) {
                                            Image(uiImage: big).interpolation(.none).resizable().frame(width: bigD, height: bigD)
                                        }
                                        let sIdx = abs(scene.me.sel_skill) % 5
                                        if sIdx < scene.skills.count, let sr = scene.skills[sIdx].icon,
                                           let realIcon = NsoAssetCache.shared.smallUIImage(sr, cacheDir: scene.img_cache) {
                                            Image(uiImage: realIcon).interpolation(.none).resizable().frame(width: bigD * 0.48, height: bigD * 0.48)
                                        } else if let icon = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big4", rect: skillIconRects[sIdx], cacheKey: "sk_\(sIdx)") {
                                            Image(uiImage: icon).interpolation(.none).resizable().frame(width: bigD * 0.48, height: bigD * 0.48)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, isPortrait ? 6 : 10)
                    .padding(.bottom, safeBottom)
                }
            }
        }
    }

    private func nsoFlagChip(_ title: String, bit: Int32, flags: UInt32) -> some View {
        let isOn = (flags & (UInt32(1) << UInt32(bit))) != 0
        return Button {
            bridge.viewerControl("toggle_flag", arg: bit)
        } label: {
            Text(isOn ? "✓ \(title)" : title)
                .font(.system(size: 10, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(isOn ? Color(red: 0.14, green: 0.50, blue: 0.20) : NsoTheme.woodDark)
                .foregroundColor(isOn ? .white : NsoTheme.creamText.opacity(0.8))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(isOn ? Color.green : NsoTheme.goldBorder.opacity(0.6), lineWidth: 1))
                .cornerRadius(5)
        }
    }

    private func nsoMenuBtn(_ title: String, isDanger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(isDanger ? Color(red: 0.58, green: 0.12, blue: 0.10) : NsoTheme.woodDark)
                .foregroundColor(isDanger ? .white : NsoTheme.goldText)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(NsoTheme.goldBorder.opacity(0.8), lineWidth: 1))
                .cornerRadius(5)
        }
    }

    private func nsoRoundHudIcon(iconName: String, badge: String?, pressed: Bool) -> some View {
        ZStack {
            if let btn = NsoAssetCache.shared.uiImage(subdir: "hd", name: pressed ? "button2" : "button") {
                Image(uiImage: btn).interpolation(.none).resizable().frame(width: 34, height: 33)
            }
            if let ic = NsoAssetCache.shared.uiImage(subdir: "hd", name: iconName) {
                Image(uiImage: ic).interpolation(.none).resizable().frame(width: 20, height: 20)
            }
            if let b = badge {
                Text(b)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 2)
                    .background(Color.black.opacity(0.7))
                    .cornerRadius(3)
                    .offset(x: 9, y: 10)
            }
        }
        .frame(width: 34, height: 33)
    }

    private func nsoArrowButton(angleDeg: Double, pressed: Binding<Bool>, action: @escaping () -> Void) -> some View {
        Button {
            pressed.wrappedValue = true
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed.wrappedValue = false }
        } label: {
            ZStack {
                if let btn = NsoAssetCache.shared.uiImage(subdir: "hd", name: pressed.wrappedValue ? "button2" : "button") {
                    Image(uiImage: btn).interpolation(.none).resizable().frame(width: 34, height: 33)
                }
                if let arr = NsoAssetCache.shared.uiImage(subdir: "hd", name: pressed.wrappedValue ? "arrow2" : "arrow") {
                    Image(uiImage: arr).interpolation(.none).resizable().frame(width: 13, height: 16).rotationEffect(.degrees(angleDeg))
                }
            }
        }
    }

    // MARK: - Authentic NSO Adaptive Camera & 60 FPS Velocity Smoothing

    private func smoothedMePosition(scene: ViewerSceneModel, now: TimeInterval) -> (CGFloat, CGFloat) {
        let dt = max(0, min(0.036, now - bridge.viewerSceneTimestamp))
        let frac = CGFloat(dt / (1.0 / 30.0))
        let sx = CGFloat(scene.me.x) + CGFloat(scene.me.vx) * frac * (scene.me.in_water ? 0.5 : 1.0)
        let sy = CGFloat(scene.me.y) + (scene.me.on_ground ? 0 : CGFloat(scene.me.vy) * frac)
        return (sx, sy)
    }

    private func computeCamera(size: CGSize, scene: ViewerSceneModel, meX: CGFloat, meY: CGFloat) -> (zoom: CGFloat, camX: CGFloat, camY: CGFloat) {
        // Exact NSOVTIDOL 420x320 proportions:
        // - Landscape: target height ~264px (showing ~18-24 tiles across!)
        // - Portrait: target width ~336px (showing ~14 tiles across cleanly — NEVER 2.7x mega-zoom!)
        let isLandscape = size.width >= size.height
        let zoom: CGFloat
        if isLandscape {
            let targetVh: CGFloat = zoomMode == 2 ? 215.0 : (zoomMode == 0 ? 320.0 : 264.0)
            zoom = max(1.10, min(2.60, size.height / targetVh))
        } else {
            let targetVw: CGFloat = zoomMode == 2 ? 256.0 : (zoomMode == 0 ? 408.0 : 336.0)
            zoom = max(0.95, min(2.15, size.width / targetVw))
        }

        let vw = size.width / zoom
        let vh = size.height / zoom
        let map = NsoAssetCache.shared.map(scene.map_id) ?? NsoAssetCache.shared.map(10)
        let mapPxW = CGFloat((map?.w ?? 80) * 24)
        let mapPxH = CGFloat((map?.h ?? 14) * 24)

        let camX: CGFloat = mapPxW <= vw
            ? (mapPxW - vw) * 0.5
            : max(0, min(mapPxW - vw, meX - vw * 0.46))
        // Anchor map bottom cleanly near screen bottom (in Portrait allow slight dark earth below controls)
        let bottomReserve: CGFloat = isLandscape ? 0.0 : 36.0
        let camY: CGFloat = mapPxH <= (vh - bottomReserve)
            ? (mapPxH - (vh - bottomReserve))
            : max(0, min(mapPxH - (vh - bottomReserve), meY - vh * 0.60))
        return (zoom, camX, camY)
    }

    private func handleWorldTap(at pt: CGPoint, viewSize: CGSize, scene: ViewerSceneModel) {
        let (zoom, camX, camY) = computeCamera(size: viewSize, scene: scene, meX: CGFloat(scene.me.x), meY: CGFloat(scene.me.y))
        let wx = Int32(pt.x / zoom + camX)
        let wy = Int32(pt.y / zoom + camY)
        bridge.tapWorld(wx: wx, wy: wy)
    }

    // MARK: - Exact Class_ab.java Horizon-Anchored 4-Layer Parallax + Sun + Drifting Clouds

    private func drawNsoParallaxBackground(
        context: inout GraphicsContext,
        vw: CGFloat, vh: CGFloat,
        camX: CGFloat, bgId rawBgId: Int,
        now: TimeInterval, gdl: Bool, scale: CGFloat
    ) {
        let cache = NsoAssetCache.shared
        context.drawLayer { (bgCtx: inout GraphicsContext) in
            bgCtx.scaleBy(x: scale, y: scale)
            if gdl {
                bgCtx.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(Color(red: 0.03, green: 0.04, blue: 0.07)))
                return
            }
            let bgId = max(0, min(NsoBgTables.layers.count - 1, rawBgId))
            bgCtx.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(NsoBgTables.skyColor(bgId)))

            // Real Sun / Moon (`bg/sun0.png` day, `bg/sun1.png` night - Class_ab lines 692-702)
            if bgId == 0 || bgId == 1 {
                if let sun = cache.swiftImage(subdir: "bg", name: "sun0") {
                    bgCtx.draw(sun, in: CGRect(x: vw * 0.72, y: 24, width: 37, height: 37))
                }
            } else if bgId == 2 {
                if let moon = cache.swiftImage(subdir: "bg", name: "sun1") {
                    bgCtx.draw(moon, in: CGRect(x: vw * 0.74, y: 22, width: 40, height: 38))
                }
            }

            // Real Drifting Clouds (`bg/cl0.png`, `cl1.png`, `cl2.png` - Class_ab lines 692-708)
            let cloudName: String? = (bgId == 0 || bgId == 1 || bgId == 7 || bgId == 11 || bgId == 12) ? "cl0"
                : (bgId == 2 ? "cl1" : ((bgId == 13 || bgId == 15) ? "cl2" : nil))
            if let cn = cloudName, let cui = cache.uiImage(subdir: "bg", name: cn), let cim = cache.swiftImage(subdir: "bg", name: cn) {
                let cw = cui.size.width
                let ch = cui.size.height
                let drift = CGFloat(now * 6.0)
                for ci in 0..<3 {
                    let span = vw + cw * 2
                    let rawX = (CGFloat(ci) * (span / 3.0) - drift - camX * 0.04).truncatingRemainder(dividingBy: span)
                    let cx = rawX < -cw ? rawX + span : rawX
                    let cy: CGFloat = 18.0 + CGFloat(ci % 2) * 26.0
                    bgCtx.draw(cim, in: CGRect(x: cx, y: cy, width: cw, height: ch))
                }
            }

            // Exact Class_ab.java lines 717-730 vertical stacking:
            // bm = vh - h(bg0); bn = bm - h(bg1); bo = bn - h(bg2); bp = bn - h(bg3) - 10!
            let row = NsoBgTables.layers[bgId]
            var imgs: [(Image, CGSize)?] = [nil, nil, nil, nil]
            for i in 0..<4 {
                let num = row[i]
                if num >= 0 {
                    let bname = "bg\(i)\(num)"
                    if let ui = cache.uiImage(subdir: "bg", name: bname),
                       let im = cache.swiftImage(subdir: "bg", name: bname), ui.size.width > 0 {
                        imgs[i] = (im, ui.size)
                    }
                }
            }
            let h0 = imgs[0]?.1.height ?? 0
            let h1 = imgs[1]?.1.height ?? 0
            let h2 = imgs[2]?.1.height ?? 0
            let h3 = imgs[3]?.1.height ?? 0

            let y0 = vh - h0
            let y1 = y0 - h1
            let y2 = y1 - h2
            let y3 = y1 - h3 - 10
            let layerYs: [CGFloat] = [y0, y1, y2, y3]
            // Exact Class_ab bit-shift parallax dividers (>>1, >>2, >>3, >>4)
            let layerDivs: [CGFloat] = [2.0, 4.0, 8.0, 16.0]

            for layerIdx in [3, 2, 1, 0] {
                guard let (im, sz) = imgs[layerIdx], sz.width > 0 else { continue }
                let shift = -(camX / layerDivs[layerIdx]).truncatingRemainder(dividingBy: sz.width)
                var bx = shift - sz.width
                while bx < vw + sz.width {
                    bgCtx.draw(im, in: CGRect(x: bx, y: layerYs[layerIdx], width: sz.width, height: sz.height))
                    bx += sz.width
                }
            }
        }
    }

    // MARK: - Complete Authentic NSOVTIDOL World & Real HUD Renderer

    private func renderWorld(context: inout GraphicsContext, size: CGSize, now: TimeInterval, scene: ViewerSceneModel, safeTop: CGFloat, safeLeft: CGFloat, safeRight: CGFloat) {
        let cache = NsoAssetCache.shared
        let mapData = cache.map(scene.map_id) ?? cache.map(10)
        let tid = max(1, min(5, scene.tile_id))
        let (meX, meY) = smoothedMePosition(scene: scene, now: now)
        let (zoom, camX, camY) = computeCamera(size: size, scene: scene, meX: meX, meY: meY)
        let vw = size.width / zoom
        let vh = size.height / zoom
        let animTick = Int(now * 20.0)

        // 1. Exact Class_ab Horizon-Anchored 4-Layer Parallax + Sun + Drifting Clouds
        drawNsoParallaxBackground(context: &context, vw: vw, vh: vh, camX: camX, bgId: scene.bg_id, now: now, gdl: scene.gdl, scale: zoom)

        // 2. World Layer (TileMap + Animated Waterfalls + Entities + Foreground Water Surface)
        context.drawLayer { (world: inout GraphicsContext) in
            world.scaleBy(x: zoom, y: zoom)
            guard let map = mapData else { return }

            let c0 = max(0, Int(floor(camX / 24)))
            let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24)))
            let r0 = max(0, Int(floor(camY / 24)))
            let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24)))

            // Pass 1: Terrain tiles + Animated Waterfalls (t/wtf, t/twtf) + Subtle Tree Parallax (Class_is.java!)
            if r0 <= r1 && c0 <= c1 {
                let wfFrame = (animTick / 2) % 4
                for r in r0...r1 {
                    let rowOff = r * map.w
                    for c in c0...c1 {
                        let v = Int(map.tiles[rowOff + c])
                        if v <= 0 { continue }
                        let drawY = CGFloat(r * 24) - camY
                        var drawX = CGFloat(c * 24) - camX

                        if !scene.gdl && NsoBgTables.isWaterfall(tileId: tid, v: v) {
                            if let wf = cache.waterFrame(sheet: "wtf", frame: wfFrame) {
                                world.draw(wf, in: CGRect(x: drawX, y: drawY, width: 24, height: 24))
                                continue
                            }
                        } else if !scene.gdl && NsoBgTables.isTopfall(tileId: tid, v: v) {
                            if let twf = cache.waterFrame(sheet: "twtf", frame: wfFrame) {
                                world.draw(twf, in: CGRect(x: drawX, y: drawY, width: 24, height: 24))
                                continue
                            }
                        } else if !scene.gdl && NsoBgTables.isTreeParallax(tileId: tid, v: v) {
                            // Exact Class_is.java line 772 subtle depth parallax on background trees!
                            let rel = drawX - vw * 0.5
                            drawX = rel * (22.0 / 24.0) + vw * 0.5
                        }

                        if let tileIm = cache.tile(tileId: tid, index: v, dark: scene.gdl) {
                            world.draw(tileIm, in: CGRect(x: drawX, y: drawY, width: 24, height: 24))
                        }
                    }
                }
            }

            // Clean subterranean earth below map bottom (NEVER repeat decorative row 13 wooden crates!)
            let mapBottomY = CGFloat(map.h * 24) - camY
            if mapBottomY < vh {
                world.fill(
                    Path(CGRect(x: 0, y: mapBottomY, width: vw, height: vh - mapBottomY + 4)),
                    with: .color(Color(red: 0.14, green: 0.09, blue: 0.05))
                )
                world.fill(
                    Path(CGRect(x: 0, y: mapBottomY, width: vw, height: 3)),
                    with: .color(Color.black.opacity(0.45))
                )
            }

            // Pass 2: Real Waypoints (`u/wpt1.png`)
            for wp in scene.waypoints {
                let wx = CGFloat((wp.min_x + wp.max_x) / 2) - camX
                let wy = CGFloat(wp.max_y) - camY
                if let wpt = cache.swiftImage(subdir: "u", name: "wpt1") {
                    let bob = CGFloat(sin(now * 5.0) * 2.5)
                    world.draw(wpt, in: CGRect(x: wx - 12, y: wy - 28 + bob, width: 24, height: 22))
                }
                drawOutlinedText(context: &world, text: "Chuyển Map", at: CGPoint(x: wx, y: wy - 36), color: Color.cyan, size: 8)
            }

            // Real NPCs (real Vietnamese names + exact Class_kd.ea PartInfo!)
            for npc in scene.npcs {
                drawEntityCharacter(
                    context: &world, x: CGFloat(npc.x) - camX, footY: CGFloat(npc.y) - camY + 2,
                    parts: npc.parts, cacheDir: scene.img_cache,
                    fallbackHead: (npc.tid % 2 == 0) ? 4 : 5, fallbackBody: 1, fallbackLeg: 2,
                    dir: 1, name: npc.name, nameColor: Color(red: 1.0, green: 0.90, blue: 0.40), bob: 0, spinAngle: 0
                )
            }

            // Real Dropped Items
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

            // Real Alive Mobs / Bosses (renders real online server PNGs from -28/-108 when downloaded!)
            for mob in scene.mobs where mob.hp > 0 && mob.status != 0 {
                let isTarget = (mob.id == scene.target_mob_id)
                drawMob(context: &world, mob: mob, mobCacheDir: scene.mob_cache, x: CGFloat(mob.x) - camX, footY: CGFloat(mob.y) - camY + 2, now: now, isTarget: isTarget)
            }

            // Real Other Players
            for p in scene.players {
                drawEntityCharacter(
                    context: &world, x: CGFloat(p.x) - camX, footY: CGFloat(p.y) - camY + 2,
                    parts: p.parts, cacheDir: scene.img_cache,
                    fallbackHead: abs(p.head) % 4, fallbackBody: 0, fallbackLeg: 0,
                    dir: p.dir, name: "\(p.name) Lv.\(p.lv)", nameColor: Color(red: 0.65, green: 0.95, blue: 0.40), bob: 0, spinAngle: 0
                )
            }

            // Real MyChar (60 FPS smoothed + Real e/d00..d04 Run Dust + Double-Jump Khinh Công + Real e/w0..w2 Water Ripples!)
            let drawMeX = meX - camX
            let drawMeY = meY - camY + 2
            if scene.me.anim == 1 && scene.me.on_ground && !scene.me.in_water {
                let dIdx = Int(now * 14.0) % 5
                let dName = scene.me.dir >= 0 ? "d0\(dIdx)" : "d1\(dIdx)"
                if let dust = cache.swiftImage(subdir: "e", name: dName) {
                    let dOff = CGFloat(-scene.me.dir) * 12.0
                    world.draw(dust, in: CGRect(x: drawMeX + dOff - 6, y: drawMeY - 7, width: 12, height: 7))
                }
            }
            let runBob: CGFloat = scene.me.anim == 1 ? CGFloat(sin(now * 18.0) * 1.4) : (scene.me.anim == 4 ? -1.8 : 0)
            let spinDeg: Double = scene.me.anim == 6 ? (now * 720.0 * Double(scene.me.dir)) : 0
            drawEntityCharacter(
                context: &world, x: drawMeX, footY: drawMeY,
                parts: scene.me.parts, cacheDir: scene.img_cache,
                fallbackHead: abs(scene.me.head) % 4, fallbackBody: 0, fallbackLeg: scene.me.anim == 1 ? (1 + Int(now * 12) % 2) : 0,
                dir: scene.me.dir, name: scene.me.name.isEmpty ? scene.user : scene.me.name,
                nameColor: Color(red: 0.45, green: 0.98, blue: 1.0), bob: runBob, spinAngle: spinDeg
            )
            if scene.me.in_water {
                let wIdx = Int(now * 8.0) % 3
                if let ripple = cache.swiftImage(subdir: "e", name: "w\(wIdx)") {
                    world.draw(ripple, in: CGRect(x: drawMeX - 13, y: drawMeY - 6, width: 26, height: 6))
                }
            }

            // Pass 3: Foreground Animated Water Flow (`t/wts.png` / `t/wts1.png`) + `t/uwt.png` + Outside Overlay (Class_is.c()!)
            if !scene.gdl && r0 <= r1 && c0 <= c1 {
                let waterSheet = tid == 4 ? "wts1" : "wts"
                let wsFrame = (animTick / 4) % 2
                for r in r0...r1 {
                    let rowOff = r * map.w
                    for c in c0...c1 {
                        let v = Int(map.tiles[rowOff + c])
                        if v <= 0 { continue }
                        let dx = CGFloat(c * 24) - camX
                        let dy = CGFloat(r * 24) - camY
                        if NsoBgTables.isWaterflow(tileId: tid, v: v) {
                            if let wim = cache.waterFrame(sheet: waterSheet, frame: wsFrame) {
                                world.opacity = 0.85
                                world.draw(wim, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                world.opacity = 1.0
                            }
                        } else if NsoBgTables.isUndergroundWater(tileId: tid, v: v) {
                            if let uwt = cache.swiftImage(subdir: "t", name: "uwt") {
                                world.opacity = 0.72
                                world.draw(uwt, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                world.opacity = 1.0
                            }
                        } else if NsoBgTables.isOutsideOverlay(tileId: tid, v: v) {
                            if let tileIm = cache.tile(tileId: tid, index: v, dark: false) {
                                world.draw(tileIm, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                        }
                    }
                }
            }

            // Skill Effects & Floating Damage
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

        // 3. EXACT Class_lw.java Top-Left Real EXP Bar + `hd/transparent` + HP/MP Bars + `hd/topbar.png`!
        let hudY = max(2, safeTop - 2)
        let hudX = max(2, safeLeft)
        // 10-segment green EXP bar across the very top edge (`Class_lw.java` lines 4487-4497)
        let expBarW = min(size.width * 0.42, 154.0)
        context.fill(Path(CGRect(x: hudX, y: hudY, width: expBarW, height: 3.5)), with: .color(Color(red: 0.16, green: 0.24, blue: 0.08)))
        let expFill = expBarW * CGFloat(max(0.05, min(1.0, Double(scene.me.exp % 10000) / 10000.0)))
        context.fill(Path(CGRect(x: hudX, y: hudY, width: expFill, height: 3.5)), with: .color(Color(red: 0.38, green: 0.82, blue: 0.14)))
        for seg in 1..<10 {
            context.fill(Path(CGRect(x: hudX + expBarW * CGFloat(seg) / 10.0, y: hudY, width: 1, height: 3.5)), with: .color(Color.black.opacity(0.6)))
        }

        if let topbar = cache.swiftImage(subdir: "hd", name: "topbar") {
            // Exact Class_lw.java lines 4500-4526 pixel layout (mc=52, me=82, topbar=141x45):
            // HP window: x=52..134, y=7..16 | MP window: x=52..106, y=23..30 | Left circle: center (25, 22)
            let ty = hudY + 4
            let hpRatio = max(0, min(1, CGFloat(scene.me.hp) / CGFloat(max(1, scene.me.max_hp))))
            let mpRatio = max(0, min(1, CGFloat(scene.me.mp) / CGFloat(max(1, scene.me.max_mp))))

            if let trans = cache.swiftImage(subdir: "hd", name: "transparent") {
                context.draw(trans, in: CGRect(x: hudX + 51, y: ty + 7, width: 82, height: 10))
                context.draw(trans, in: CGRect(x: hudX + 24, y: ty + 20, width: 84, height: 10))
            }
            context.fill(Path(CGRect(x: hudX + 52, y: ty + 7, width: 82.0 * hpRatio, height: 9)), with: .color(Color(red: 0.90, green: 0.02, blue: 0.08)))
            context.fill(Path(CGRect(x: hudX + 52, y: ty + 23, width: 54.0 * mpRatio, height: 7)), with: .color(Color(red: 0.00, green: 0.34, blue: 0.90)))
            context.draw(topbar, in: CGRect(x: hudX, y: ty, width: 141, height: 45))

            // Exact Class_lw.java: Level number + EXP% centered inside the left circle medallion!
            let expPct = Double(scene.me.exp % 10000) / 100.0
            drawOutlinedText(context: &context, text: "\(scene.me.lv)", at: CGPoint(x: hudX + 25, y: ty + 15), color: NsoTheme.goldText, size: 12)
            drawOutlinedText(context: &context, text: String(format: "%.1f%%", expPct), at: CGPoint(x: hudX + 25, y: ty + 28), color: Color(red: 0.65, green: 1.0, blue: 0.45), size: 7.5)
            drawOutlinedText(context: &context, text: "\(scene.me.hp)", at: CGPoint(x: hudX + 92, y: ty + 11.5), color: .white, size: 8)
            drawOutlinedText(context: &context, text: "\(scene.me.mp)", at: CGPoint(x: hudX + 79, y: ty + 26.5), color: .white, size: 7.5)
        }

        // 4. EXACT Class_is.b() Top-Right Real Minimap (`hd/mapborder.png` + `t/mini_<tileId>.png`!)
        if let mapBorder = cache.swiftImage(subdir: "hd", name: "mapborder"), let map = mapData {
            let boxW: CGFloat = 82
            let boxH: CGFloat = 56
            let mx = size.width - boxW - max(6, safeRight)
            let my = hudY + 4
            let inner = CGRect(x: mx + 4, y: my + 4, width: boxW - 8, height: boxH - 8)
            context.fill(Path(inner), with: .color(Color.black.opacity(0.84)))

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
                let dx = inner.minX + max(0, min(inner.width - 2.5, (CGFloat(m.x) / mapPxW) * inner.width))
                let dy = inner.minY + max(0, min(inner.height - 2.5, (CGFloat(m.y) / mapPxH) * inner.height))
                context.fill(Path(CGRect(x: dx, y: dy, width: 2.5, height: 2.5)), with: .color(.orange))
            }
            // Exact Class_is.java lines 810-813: white 5x5 border + bright red 3x3 center dot for MyChar!
            let px = inner.minX + max(2, min(inner.width - 3, (meX / mapPxW) * inner.width))
            let py = inner.minY + max(2, min(inner.height - 3, (meY / mapPxH) * inner.height))
            context.fill(Path(CGRect(x: px - 2.5, y: py - 2.5, width: 5, height: 5)), with: .color(.white))
            context.fill(Path(CGRect(x: px - 1.5, y: py - 1.5, width: 3, height: 3)), with: .color(.red))

            context.draw(mapBorder, in: CGRect(x: mx, y: my, width: boxW, height: boxH))
            let rightEdge = size.width - max(8, safeRight)
            let mapLabel = scene.preview ? "\(scene.map_name) [\(scene.map_id)] (Offline)" : "\(scene.map_name) [\(scene.map_id)] · K\(scene.zone_id)"
            drawOutlinedText(context: &context, text: mapLabel, at: CGPoint(x: rightEdge, y: my + boxH + 10), color: NsoTheme.goldText, size: 9.5, anchor: .trailing)
            drawOutlinedText(context: &context, text: "X:\(Int(meX)) Y:\(Int(meY)) · \(scene.server_name) v\(scene.ver)", at: CGPoint(x: rightEdge, y: my + boxH + 21), color: .white, size: 8.5, anchor: .trailing)
            if !scene.preview {
                drawOutlinedText(context: &context, text: "\(scene.me.yen) Yên · \(scene.me.xu) Xu", at: CGPoint(x: rightEdge, y: my + boxH + 32), color: Color(red: 0.72, green: 0.98, blue: 0.65), size: 8.5, anchor: .trailing)
            }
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
        let drawX = flip ? (x - CGFloat(sr.dx) - w) : (x + CGFloat(sr.dx))
        let drawY = footY + CGFloat(sr.dy) + bob
        drawFlipped(&context, image: im, rect: CGRect(x: drawX, y: drawY, width: w, height: h), flip: flip)
    }

    private func drawCharacterSprites(
        _ context: inout GraphicsContext, x: CGFloat, footY: CGFloat,
        parts: PartSetModel?, cacheDir: String,
        fallbackHead: Int, fallbackBody: Int, fallbackLeg: Int,
        flip: Bool, bob: CGFloat
    ) {
        let cache = NsoAssetCache.shared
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
    }

    private func drawEntityCharacter(
        context: inout GraphicsContext, x: CGFloat, footY: CGFloat,
        parts: PartSetModel?, cacheDir: String,
        fallbackHead: Int, fallbackBody: Int, fallbackLeg: Int,
        dir: Int, name: String, nameColor: Color, bob: CGFloat, spinAngle: Double
    ) {
        let flip = dir < 0
        context.fill(Path(ellipseIn: CGRect(x: x - 11, y: footY - 4, width: 22, height: 6)), with: .color(Color.black.opacity(0.42)))

        if abs(spinAngle) > 1.0 {
            context.drawLayer { (spinCtx: inout GraphicsContext) in
                spinCtx.translateBy(x: x, y: footY - 22)
                spinCtx.rotate(by: .degrees(spinAngle))
                spinCtx.translateBy(x: -x, y: -(footY - 22))
                drawCharacterSprites(&spinCtx, x: x, footY: footY, parts: parts, cacheDir: cacheDir, fallbackHead: fallbackHead, fallbackBody: fallbackBody, fallbackLeg: fallbackLeg, flip: flip, bob: bob)
            }
        } else {
            drawCharacterSprites(&context, x: x, footY: footY, parts: parts, cacheDir: cacheDir, fallbackHead: fallbackHead, fallbackBody: fallbackBody, fallbackLeg: fallbackLeg, flip: flip, bob: bob)
        }
        drawOutlinedText(context: &context, text: name, at: CGPoint(x: x, y: footY - 48 + bob), color: nameColor, size: 10)
    }

    private func drawMob(context: inout GraphicsContext, mob: ViewerMobModel, mobCacheDir: String, x: CGFloat, footY: CGFloat, now: TimeInterval, isTarget: Bool) {
        let cache = NsoAssetCache.shared
        let bounce = CGFloat(sin(now * 4.5 + Double(mob.id)) * 1.4)
        let animFrame = Int(now * 6.0 + Double(mob.id)) % 4

        let topY: CGFloat
        if let (mobIm, mobSz) = cache.mobFrame(tid: mob.tid, frame: animFrame, mobCacheDir: mobCacheDir, now: now) {
            // REAL ONLINE SERVER MOB PNG downloaded via -28/-108!
            let mw = max(18, min(96, mobSz.width))
            let mh = max(18, min(96, mobSz.height))
            context.fill(Path(ellipseIn: CGRect(x: x - mw * 0.38, y: footY - 4, width: mw * 0.76, height: 6)), with: .color(Color.black.opacity(0.4)))
            context.draw(mobIm, in: CGRect(x: x - mw * 0.5, y: footY - mh + bounce, width: mw, height: mh))
            topY = footY - mh - 4
        } else {
            let scale: CGFloat = mob.is_boss ? 0.95 : 0.62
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
            topY = footY - 54 * scale
        }

        drawOutlinedText(context: &context, text: "\(mob.name) Lv.\(mob.lv)", at: CGPoint(x: x, y: topY - 8), color: mob.is_boss ? Color.orange : Color.white, size: 9)
        let hpRatio = max(0, min(1, CGFloat(mob.hp) / CGFloat(max(1, mob.max_hp))))
        context.fill(Path(CGRect(x: x - 22, y: topY - 2, width: 44, height: 5)), with: .color(.black))
        context.fill(Path(CGRect(x: x - 21, y: topY - 1, width: 42 * hpRatio, height: 3)), with: .color(.red))

        if isTarget, let focusIm = cache.swiftImage(subdir: "hd", name: "focus") {
            let arrowBob = CGFloat(sin(now * 8.0) * 3.0)
            context.draw(focusIm, in: CGRect(x: x - 9, y: topY - 28 + arrowBob, width: 18, height: 18))
        }
    }

    // MARK: - Real In-Game Bag Sheet & Zone Sheet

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
