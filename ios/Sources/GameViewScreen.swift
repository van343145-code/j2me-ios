import SwiftUI
import UIKit

// MARK: - Complete NSOVTIDOL.jar Asset Cache (335 real bundled assets + dynamic -28/-115 SmallImage & -28/-108 Mob PNGs)

final class NsoAssetCache {
    static let shared = NsoAssetCache()
    private var uiImages: [String: UIImage] = [:]
    private var croppedUIImages: [String: UIImage] = [:]
    private var slicedImages: [String: Image] = [:]
    private var mobImages: [String: (Image, CGSize)] = [:]
    private var mobRawCG: [Int: CGImage] = [:]
    private var mobMissTicks: [String: TimeInterval] = [:]
    private var smallMissTicks: [Int: TimeInterval] = [:]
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
        slicedImages[key] = im
        return im
    }

    func cropUIImage(subdir: String, sheet: String, rect: CGRect, cacheKey: String) -> UIImage? {
        if let c = croppedUIImages[cacheKey] { return c }
        guard let cg = uiImage(subdir: subdir, name: sheet)?.cgImage else { return nil }
        let clamped = rect.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard clamped.width >= 1, clamped.height >= 1, let sub = cg.cropping(to: clamped) else { return nil }
        let out = UIImage(cgImage: sub)
        croppedUIImages[keyOrFallback(cacheKey)] = out
        return out
    }

    private func keyOrFallback(_ k: String) -> String { k }

    /// Resolves a REAL server SmallImage (`Big0..Big4` atlas OR dynamic `cache/img/<id>.png` with exact `Class_fn.java:163` 3-frame vertical strip slicing when `height > 35`!).
    func smallImageWithSize(_ sr: SmallRectModel, cacheDir: String, now: TimeInterval = 0) -> (Image, CGSize)? {
        if sr.b >= 0 && sr.b <= 4 && sr.w > 0 && sr.h > 0 {
            let rect = CGRect(x: sr.x, y: sr.y, width: sr.w, height: sr.h)
            guard let im = crop(subdir: "img", sheet: "Big\(sr.b)", rect: rect, cacheKey: "si_\(sr.id)_\(sr.b)_\(sr.x)_\(sr.y)") else { return nil }
            return (im, CGSize(width: sr.w, height: sr.h))
        }
        guard sr.id >= 0, !cacheDir.isEmpty else { return nil }
        guard let ui = loadDynamicSmallUI(id: sr.id, cacheDir: cacheDir, now: now),
              let cg = ui.cgImage, cg.width > 0, cg.height > 0 else { return nil }

        // Exact Class_fn.java:163-170: dynamic SmallImage with height > 35 is a 3-frame vertical animated strip!
        if cg.height > 35 {
            let fh = max(1, cg.height / 3)
            let fIdx = now > 0 ? (Int(now * 8.0) % 3) : 0
            let key = "dyn3_\(sr.id)_\(fIdx)"
            if let cached = slicedImages[key] {
                return (cached, CGSize(width: cg.width, height: fh))
            }
            let cropRect = CGRect(x: 0, y: fIdx * fh, width: cg.width, height: fh)
            if let sub = cg.cropping(to: cropRect) {
                let im = Image(decorative: sub, scale: 1.0).interpolation(.none)
                slicedImages[key] = im
                return (im, CGSize(width: cg.width, height: fh))
            }
        }

        let key = "dyn_\(sr.id)"
        if let c = slicedImages[key] { return (c, CGSize(width: cg.width, height: cg.height)) }
        let im = Image(decorative: cg, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return (im, CGSize(width: cg.width, height: cg.height))
    }

    func smallUIImage(_ sr: SmallRectModel, cacheDir: String) -> UIImage? {
        if sr.b >= 0 && sr.b <= 4 && sr.w > 0 && sr.h > 0 {
            let rect = CGRect(x: sr.x, y: sr.y, width: sr.w, height: sr.h)
            return cropUIImage(subdir: "img", sheet: "Big\(sr.b)", rect: rect, cacheKey: "siu_\(sr.id)_\(sr.b)_\(sr.x)_\(sr.y)")
        }
        guard sr.id >= 0, !cacheDir.isEmpty else { return nil }
        guard let raw = loadDynamicSmallUI(id: sr.id, cacheDir: cacheDir, now: Date().timeIntervalSince1970),
              let cg = raw.cgImage else { return nil }
        if cg.height > 35 {
            let fh = max(1, cg.height / 3)
            let key = "dynu_f0_\(sr.id)"
            if let c = croppedUIImages[key] { return c }
            if let sub = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: fh)) {
                let out = UIImage(cgImage: sub)
                croppedUIImages[key] = out
                return out
            }
        }
        return raw
    }

    private func loadDynamicSmallUI(id: Int, cacheDir: String, now: TimeInterval) -> UIImage? {
        let key = "dynu_\(id)"
        if let c = croppedUIImages[key] { return c }
        if now > 0, let miss = smallMissTicks[id], (now - miss) < 0.7 {
            return nil
        }
        let path = "\(cacheDir)/\(id).png"
        if let ui = UIImage(contentsOfFile: path), ui.size.width > 0 {
            croppedUIImages[key] = ui
            smallMissTicks.removeValue(forKey: id)
            return ui
        }
        if now > 0 {
            smallMissTicks[id] = now
        }
        return nil
    }

    /// Crops an atlas sub-rect from `cache/mob/<tid>_0.png` (`Class_ci.java:1037-1054`)!
    func mobAtlasPart(tid: Int, rect: MobSubRectModel, mobCacheDir: String, now: TimeInterval) -> Image? {
        guard tid >= 0, rect.w > 0, rect.h > 0, !mobCacheDir.isEmpty else { return nil }
        let key = "moba_\(tid)_\(rect.x)_\(rect.y)_\(rect.w)_\(rect.h)"
        if let c = slicedImages[key] { return c }
        let sheetCG: CGImage
        if let existing = mobRawCG[tid] {
            sheetCG = existing
        } else {
            let missKey = "mob_\(tid)_0"
            if let lastMiss = mobMissTicks[missKey], (now - lastMiss) < 1.0 {
                return nil
            }
            let path = "\(mobCacheDir)/\(tid)_0.png"
            guard let ui = UIImage(contentsOfFile: path), let cg = ui.cgImage, cg.width > 0, cg.height > 0 else {
                mobMissTicks[missKey] = now
                return nil
            }
            mobRawCG[tid] = cg
            mobMissTicks.removeValue(forKey: missKey)
            sheetCG = cg
        }
        let clamped = CGRect(x: rect.x, y: rect.y, width: rect.w, height: rect.h)
            .intersection(CGRect(x: 0, y: 0, width: sheetCG.width, height: sheetCG.height))
        guard clamped.width >= 1, clamped.height >= 1, let sub = sheetCG.cropping(to: clamped) else { return nil }
        let im = Image(decorative: sub, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return im
    }

    /// Loads REAL server-downloaded Mob PNG frames from `cache/mob/<tid>_<frame>.png` (from -28/-108)!
    func mobFrame(tid: Int, frame: Int, mobCacheDir: String, now: TimeInterval) -> (Image, CGSize)? {
        guard tid >= 0, !mobCacheDir.isEmpty else { return nil }
        let fIdx = max(0, frame)
        let key = "mob_\(tid)_\(fIdx)"
        if let cached = mobImages[key] { return cached }
        if let lastMiss = mobMissTicks[key], (now - lastMiss) < 1.0 {
            if fIdx > 0, let f0 = mobImages["mob_\(tid)_0"] { return f0 }
            return nil
        }
        let path = "\(mobCacheDir)/\(tid)_\(fIdx).png"
        if let ui = UIImage(contentsOfFile: path), let cg = ui.cgImage, cg.width > 0, cg.height > 0 {
            if fIdx == 0 { mobRawCG[tid] = cg }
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
        [8, 8, 8, 7],     // 9: Sunset / Đền Orochi
        [9, -1, -1, 8],   // 10: Underground
        [10, -1, -1, 9],  // 11: Canyon
        [11, -1, -1, -1], // 12: Mist
        [13, 13, -1, -1], // 13: Night Cave
        [14, 14, 14, -1], // 14: Sky Mountain
        [15, 15, -1, -1], // 15: Lava / Red Cave
        [16, 16, 16, -1]  // 16: Dusk
    ]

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

// MARK: - Fullscreen 100% Authentic MicroEmulator / NSOVTIDOL GameViewScreen

struct GameViewScreen: View {
    @ObservedObject var bridge: CoreBridge

    @State private var activeDir: Int8 = 0
    @State private var dpadJumpTriggered = false
    @State private var isLeftHeld = false
    @State private var isRightHeld = false
    @State private var isUpHeld = false
    @State private var isDownHeld = false
    @State private var isAttackPressed = false
    @State private var isFocusPressed = false
    @State private var zoomMode: Int = 1 // 0=Xa, 1=Chuẩn 420x320, 2=Gần
    @State private var showVtHud: Bool = true
    @State private var showGameMenu = false
    @State private var menuSubTab: Int = 0 // 0=Auto/Train, 1=Hiển thị & Khu
    @State private var showBagSheet = false
    @State private var showZoneSheet = false
    @State private var showPreviewMapPicker = false
    @State private var previewMapId: Int = 10
    @State private var showChatBar = false
    @State private var chatDraft = ""

    // Clean fallback sprite crops from Big0.png & Big3.png (used only before -28/-115 PNGs finish downloading)
    private let headRects: [CGRect] = [
        CGRect(x: 31,  y: 38,  width: 18, height: 20),
        CGRect(x: 30,  y: 80,  width: 19, height: 20),
        CGRect(x: 32,  y: 0,   width: 16, height: 18),
        CGRect(x: 31,  y: 100, width: 18, height: 20),
        CGRect(x: 236, y: 58,  width: 20, height: 22),
        CGRect(x: 234, y: 191, width: 22, height: 25)
    ]
    private let bodyRects: [CGRect] = [
        CGRect(x: 145, y: 8,  width: 15, height: 11),
        CGRect(x: 167, y: 30, width: 16, height: 11)
    ]
    private let legRects: [CGRect] = [
        CGRect(x: 144, y: 18, width: 16, height: 10),
        CGRect(x: 161, y: 19, width: 22, height: 10),
        CGRect(x: 167, y: 41, width: 18, height: 9)
    ]
    private let fxRects: [CGRect] = [
        CGRect(x: 80,  y: 95,  width: 28, height: 24),
        CGRect(x: 114, y: 132, width: 26, height: 24),
        CGRect(x: 145, y: 30,  width: 21, height: 20),
        CGRect(x: 217, y: 95,  width: 22, height: 22),
        CGRect(x: 161, y: 80,  width: 24, height: 22)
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
                    NsoLogoHeader(scale: 1.0, subtitle: "[Vạn Trần Idol]")
                    ProgressView().tint(NsoPalette.yellowInput)
                    NsoOutlinedLabel(text: "Đang mở phiên game...", size: 12, color: NsoPalette.creamText)
                    NsoCloudButton(title: "← Về QLTK", selected: false, fontSize: 12, height: 28) {
                        bridge.closeViewer()
                    }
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

    // MARK: - 1:1 Class_ff (`nso_2_login_scr.png`) & Class_em (`nsovtidol_boot_6.png`) Login / Handshake Screen

    private func connectionStatusScreen(scene: ViewerSceneModel, accounts: [AccountItemModel]) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 10) {
                // Exact MicroEmulator Class_em / Class_ff Top Header
                HStack {
                    Text("(Lite) NSOVTIDOL")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    NsoOutlinedLabel(text: "[Vạn Trần Idol]", size: 12, color: NsoPalette.yellowInput)
                    Spacer()
                    Text(scene.ver)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.gray)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                if accounts.count > 1 {
                    HStack(spacing: 8) {
                        NsoCloudButton(title: "◀ Nick trước", fontSize: 10.5, height: 24) {
                            stepAccount(delta: -1, accounts: accounts, currentId: scene.account_id)
                        }
                        NsoOutlinedLabel(text: scene.user, size: 12, color: NsoPalette.goldTitle)
                        NsoCloudButton(title: "Nick sau ▶", fontSize: 10.5, height: 24) {
                            stepAccount(delta: 1, accounts: accounts, currentId: scene.account_id)
                        }
                    }
                }

                Spacer()

                // Official Ninja School Online Logo (`u/nso_logo.png`) + Silver-Cornered Login Box (`hd/bd0.png`)
                NsoLogoHeader(scale: 1.15)

                NsoWoodPanel(contentPadding: 12) {
                    VStack(spacing: 8) {
                        // Recessed yellow fields matching `cunaitaitu` / `**********` in `nso_2_login_scr.png`!
                        HStack {
                            Text(scene.user)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(NsoPalette.yellowInput)
                            Spacer()
                            Text("Máy chủ: \(scene.server_name)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(NsoPalette.creamText)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(NsoPalette.inputWell)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(NsoPalette.inputBorder, lineWidth: 1.2))

                        HStack(spacing: 6) {
                            Circle()
                                .fill(scene.phase == "ERROR" ? Color.red : (scene.phase == "OFFLINE" ? Color.gray : NsoPalette.onlineGreen))
                                .frame(width: 8, height: 8)
                            Text(scene.status)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(NsoPalette.inputWell)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(NsoPalette.inputBorder, lineWidth: 1.2))

                        if !scene.logs.isEmpty {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(Array(scene.logs.suffix(8).enumerated()), id: \.offset) { _, line in
                                        Text(line)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundColor(NsoPalette.onlineGreen)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .padding(6)
                            }
                            .frame(maxHeight: 96)
                            .background(Color.black.opacity(0.65))
                            .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 0.8))
                        }
                    }
                }
                .frame(maxWidth: 340)
                .padding(.horizontal, 16)

                Spacer()

                // Exact Class_ff Bottom Cloud Bar (`← QLTK` | `161 Map Offline` | `OK / Đăng nhập`)
                HStack(spacing: 8) {
                    NsoCloudButton(title: "← QLTK", selected: false, fontSize: 12, height: 29) {
                        bridge.closeViewer()
                    }
                    NsoCloudButton(title: "Xem 161 Map", selected: false, fontSize: 11, height: 29) {
                        bridge.enterMapPreview(mapId: UInt16(scene.map_id))
                    }
                    Spacer()
                    if scene.phase != "OFFLINE" && scene.phase != "ERROR" {
                        NsoCloudButton(title: "Dừng", selected: false, textColor: .orange, fontSize: 11.5, height: 29) {
                            bridge.stopAccount(scene.account_id)
                        }
                    }
                    NsoCloudButton(
                        title: (scene.phase == "OFFLINE" || scene.phase == "ERROR") ? "OK · Đăng Nhập" : "Kết Nối Lại",
                        selected: true,
                        fontSize: 12,
                        height: 29
                    ) {
                        bridge.startAccount(scene.account_id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
        }
    }

    // MARK: - Authentic NSO Character Select Screen (Renders REAL Equipped `PartSetModel` Outfits!)

    private func charSelectScreen(scene: ViewerSceneModel, accounts: [AccountItemModel]) -> some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
                Canvas { ctx, sz in
                    drawNsoParallaxBackground(
                        context: &ctx,
                        vw: sz.width / 1.5,
                        vh: sz.height / 1.5,
                        camX: CGFloat(tl.date.timeIntervalSince1970 * 8.0),
                        bgId: 0,
                        mapBottomScreenY: sz.height / 1.5,
                        now: tl.date.timeIntervalSince1970,
                        gdl: false,
                        scale: 1.5
                    )
                }
            }
            .ignoresSafeArea()
            .overlay(Color.black.opacity(0.32).ignoresSafeArea())

            VStack(spacing: 12) {
                HStack {
                    NsoOutlinedLabel(text: "[Vạn Trần Idol] · Chọn Nhân Vật", size: 12.5, color: NsoPalette.yellowInput)
                    Spacer()
                    NsoCloudButton(title: "← QLTK", selected: false, fontSize: 11.5, height: 27) {
                        bridge.closeViewer()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                NsoLogoHeader(scale: 1.0)

                Spacer()

                if scene.char_slots.isEmpty {
                    NsoWoodPanel(contentPadding: 16) {
                        NsoOutlinedLabel(text: "Tài khoản chưa tạo nhân vật trên máy chủ \(scene.server_name).", size: 12, color: NsoPalette.creamText)
                    }
                    .frame(maxWidth: 320)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(scene.char_slots) { slot in
                                NsoWoodPanel(contentPadding: 10) {
                                    VStack(spacing: 6) {
                                        // Real Character Sprite Pedestal using `slot.parts`!
                                        TimelineView(.animation(minimumInterval: 1.0 / 12.0)) { tl in
                                            Canvas { cCtx, cSz in
                                                var subCtx = cCtx
                                                subCtx.scaleBy(x: 1.45, y: 1.45)
                                                let cx = (cSz.width / 1.45) * 0.5
                                                let fy = (cSz.height / 1.45) - 6
                                                subCtx.fill(
                                                    Path(ellipseIn: CGRect(x: cx - 12, y: fy - 4, width: 24, height: 6)),
                                                    with: .color(Color.black.opacity(0.45))
                                                )
                                                drawCharacterSprites(
                                                    &subCtx,
                                                    x: cx,
                                                    footY: fy,
                                                    parts: slot.parts,
                                                    cacheDir: scene.img_cache,
                                                    fallbackHead: abs(slot.head) % headRects.count,
                                                    fallbackBody: 0,
                                                    fallbackLeg: 0,
                                                    flip: false,
                                                    bob: 0,
                                                    now: tl.date.timeIntervalSince1970
                                                )
                                            }
                                        }
                                        .frame(width: 82, height: 74)

                                        NsoOutlinedLabel(text: slot.name, size: 13, color: NsoPalette.yellowInput)
                                            .lineLimit(1)
                                        NsoOutlinedLabel(text: "Lv.\(slot.lv)", size: 11.5, color: .white, monospaced: true)
                                        Text(slot.sect.isEmpty ? "Chưa vào trường" : slot.sect)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundColor(NsoPalette.creamText)
                                            .lineLimit(1)

                                        NsoCloudButton(title: "Vào Game", selected: true, fontSize: 11.5, height: 27, expand: true) {
                                            bridge.viewerSelectChar(slot.name)
                                        }
                                    }
                                    .frame(width: 118)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                Spacer()
            }
        }
    }

    // MARK: - 1:1 MicroEmulator In-Game Viewport (Portrait Non-Overlapping Deck + Landscape 420x320 Full-Bleed!)

    private func inGameViewport(scene: ViewerSceneModel, accounts: [AccountItemModel]) -> some View {
        GeometryReader { geo in
            let isPortrait = geo.size.height > geo.size.width
            let safeTop = max(4, geo.safeAreaInsets.top)
            let safeBottom = max(6, geo.safeAreaInsets.bottom)
            let safeLeft = max(4, geo.safeAreaInsets.leading)
            let safeRight = max(6, geo.safeAreaInsets.trailing)
            let deckHeight: CGFloat = isPortrait ? (138 + safeBottom) : 0

            ZStack {
                VStack(spacing: 0) {
                    // UPPER / FULL GAME CANVAS (In Portrait, stops cleanly ABOVE the wooden control deck so water/mobs at row 13 are NEVER covered!)
                    ZStack {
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
                                        safeRight: safeRight,
                                        isPortrait: isPortrait
                                    )
                                }
                            }
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onEnded { val in
                                        if abs(val.translation.width) < 16 && abs(val.translation.height) < 16 {
                                            handleWorldTap(at: val.location, viewSize: canvasGeo.size, scene: scene, isPortrait: isPortrait)
                                        }
                                    }
                            )
                        }

                        // Authentic Top Bar Interactive Hit Targets (`gold_1_kojin.png` layout!)
                        topHudOverlay(scene: scene, accounts: accounts, safeTop: safeTop, safeRight: safeRight, isPortrait: isPortrait)

                        // Landscape Full-Bleed Bottom Corner Controls (matching `gold_1_kojin.png` 1:1!)
                        if !isPortrait {
                            VStack(spacing: 3) {
                                Spacer()
                                if let lastChat = scene.chat.last {
                                    NsoOutlinedLabel(text: lastChat, size: 10.5, color: .white)
                                        .lineLimit(1)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(Color.black.opacity(0.50))
                                        .cornerRadius(4)
                                }
                                HStack(alignment: .bottom, spacing: 8) {
                                    dpadAndPotionsCluster(scene: scene, compact: false)
                                    Spacer(minLength: 4)
                                    skillsAndBigAttackCluster(scene: scene, compact: false)
                                }
                                .padding(.horizontal, max(10, safeLeft))
                                .padding(.bottom, max(6, safeBottom))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // PORTRAIT DEDICATED WOODEN CONTROL DECK (`138pt` below game canvas — zero overlap with bottom mobs/water!)
                    if isPortrait {
                        portraitWoodenControlDeck(scene: scene, safeBottom: safeBottom)
                            .frame(height: deckHeight)
                    }
                }
                .ignoresSafeArea()

                // Chat Input Bar Modal Strip
                if showChatBar {
                    VStack {
                        Spacer()
                        NsoWoodPanel(contentPadding: 8) {
                            HStack(spacing: 6) {
                                NsoRecessedInput(placeholder: "Nhập chat trong khu...", text: $chatDraft)
                                NsoCloudButton(title: "Gửi", selected: true, fontSize: 11.5, height: 28) {
                                    let trimmed = chatDraft.trimmingCharacters(in: .whitespaces)
                                    if !trimmed.isEmpty {
                                        bridge.viewerSendChat(trimmed)
                                    }
                                    chatDraft = ""
                                    showChatBar = false
                                }
                                NsoCloudButton(title: "✕", selected: false, fontSize: 11.5, height: 28) {
                                    showChatBar = false
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, isPortrait ? deckHeight + 6 : 74)
                    }
                }

                // Authentic `gold_3_zmod_home.png` Silver-Cornered In-Game `VTninjaPro` Setup Modal
                if showGameMenu {
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()
                        .onTapGesture { showGameMenu = false }
                    inGameZModModal(scene: scene, isPortrait: isPortrait)
                }

                // Authentic Wooden NPC Menu Dialog (ONLY real interactive CMD -24/39/40 dialogs — CMD 38 promo bubbles are already suppressed!)
                if let dlg = scene.npc_dialog {
                    NsoWoodPanel(titleBadge: dlg.title, contentPadding: 10) {
                        VStack(spacing: 7) {
                            Text(dlg.text)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(NsoPalette.creamText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if !dlg.options.isEmpty {
                                ScrollView {
                                    VStack(spacing: 5) {
                                        ForEach(Array(dlg.options.enumerated()), id: \.offset) { idx, opt in
                                            NsoCloudButton(title: "\(idx + 1). \(opt)", selected: idx == 0, fontSize: 11.5, height: 27, expand: true) {
                                                bridge.viewerControl("npc_choice", arg: Int32(idx))
                                            }
                                        }
                                    }
                                }
                                .frame(maxHeight: 150)
                            }
                            NsoCloudButton(title: "Đóng", selected: false, fontSize: 11.5, height: 26, expand: true) {
                                bridge.viewerControl("close_dialog")
                            }
                        }
                    }
                    .frame(maxWidth: 320)
                    .padding(.horizontal, 16)
                }

                // Authentic NSO Dead / Revive Wooden Prompt
                if !scene.preview && scene.me.hp <= 0 {
                    NsoWoodPanel(titleBadge: "Nhân Vật Tử Nạn", contentPadding: 12) {
                        VStack(spacing: 8) {
                            NsoOutlinedLabel(text: "Chọn cách hồi sinh nhân vật:", size: 11.5, color: NsoPalette.creamText)
                            HStack(spacing: 8) {
                                NsoCloudButton(title: "Về Làng", selected: false, fontSize: 11.5, height: 28, expand: true) {
                                    bridge.viewerControl("revive_town")
                                }
                                NsoCloudButton(title: "Hồi Sinh Tại Chỗ", selected: true, fontSize: 11.5, height: 28, expand: true) {
                                    bridge.viewerControl("revive_here")
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 290)
                }
            }
        }
    }

    // MARK: - Top Bar Hit Targets (`gold_1_kojin.png` 1:1 — `hd/menu.png` + `hd/chat.png` right next to `hd/mapborder.png`!)

    private func topHudOverlay(
        scene: ViewerSceneModel,
        accounts: [AccountItemModel],
        safeTop: CGFloat,
        safeRight: CGFloat,
        isPortrait: Bool
    ) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                // Reserve space over top-left `hd/topbar.png` (141x45) — tap topbar to toggle yellow VTStatusHud!
                Color.clear
                    .frame(width: 142, height: 48)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        showVtHud.toggle()
                    }

                Spacer(minLength: 2)

                // Top-Center Compact `[Vạn Trần Idol]` + Quick Switcher (1:1 with `gold_1_kojin.png`!)
                VStack(spacing: 2) {
                    NsoOutlinedLabel(
                        text: "[Vạn Trần Idol]",
                        size: isPortrait ? 10 : 11,
                        color: NsoPalette.onlineGreen
                    )
                    HStack(spacing: 4) {
                        if accounts.count > 1 {
                            Button {
                                stepAccount(delta: -1, accounts: accounts, currentId: scene.account_id)
                            } label: {
                                NsoOutlinedLabel(text: "◀", size: 9.5, color: NsoPalette.yellowInput)
                            }
                        }
                        Button {
                            if scene.preview {
                                previewMapId = scene.map_id
                                showPreviewMapPicker = true
                            } else {
                                bridge.toggleAuto(scene.account_id)
                                bridge.refreshViewer()
                            }
                        } label: {
                            NsoOutlinedLabel(
                                text: scene.preview ? "Map #\(scene.map_id)" : (scene.auto ? "AUTO:BẬT" : "AUTO:TẮT"),
                                size: 9.5,
                                color: scene.auto ? NsoPalette.yellowInput : .orange
                            )
                        }
                        if accounts.count > 1 {
                            Button {
                                stepAccount(delta: 1, accounts: accounts, currentId: scene.account_id)
                            } label: {
                                NsoOutlinedLabel(text: "▶", size: 9.5, color: NsoPalette.yellowInput)
                            }
                        }
                        Text("·").font(.system(size: 9)).foregroundColor(.gray)
                        Button {
                            NsoOrientationHelper.setLandscape(isPortrait)
                        } label: {
                            NsoOutlinedLabel(text: isPortrait ? "Ngang" : "Dọc", size: 9.5, color: .cyan)
                        }
                        Text("·").font(.system(size: 9)).foregroundColor(.gray)
                        Button {
                            bridge.closeViewer()
                        } label: {
                            NsoOutlinedLabel(text: "QLTK", size: 9.5, color: Color(red: 1.0, green: 0.52, blue: 0.45))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.45))
                    .cornerRadius(4)
                }
                .padding(.top, 4)

                Spacer(minLength: 2)

                // Top-Right: `hd/menu.png` + `hd/chat.png` IMMEDIATELY LEFT OF `hd/mapborder.png` Minimap (exact `gold_1_kojin.png`!)
                HStack(alignment: .top, spacing: 4) {
                    Button {
                        showGameMenu.toggle()
                    } label: {
                        if let img = NsoAssetCache.shared.uiImage(subdir: "hd", name: "menu") {
                            Image(uiImage: img).interpolation(.none).resizable().frame(width: 27, height: 27)
                        }
                    }
                    .padding(.top, 6)

                    if !scene.preview {
                        Button {
                            showChatBar.toggle()
                        } label: {
                            if let img = NsoAssetCache.shared.uiImage(subdir: "hd", name: "chat") {
                                Image(uiImage: img).interpolation(.none).resizable().frame(width: 27, height: 27)
                            }
                        }
                        .padding(.top, 6)
                    }

                    // Hit area over `hd/mapborder.png` minimap (76x52) -> opens Zone / Map Picker!
                    Color.clear
                        .frame(width: 78, height: 54)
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
                .padding(.trailing, max(4, safeRight - 2))
            }
            .padding(.top, safeTop)

            Spacer()
        }
    }

    // MARK: - Portrait Dedicated Wooden Control Deck (Zero Overlap with Map Bottom!)

    private func portraitWoodenControlDeck(scene: ViewerSceneModel, safeBottom: CGFloat) -> some View {
        NsoWoodPanel(contentPadding: 6) {
            VStack(spacing: 5) {
                // Quick Utility Strip (Chat preview + Qua Map + Khu + HUD + Xoay Ngang 420x320)
                HStack(spacing: 5) {
                    if let lastChat = scene.chat.last {
                        Text(lastChat)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(NsoPalette.yellowInput)
                            .lineLimit(1)
                    } else {
                        Text("\(scene.map_name) [\(scene.map_id)] · K\(scene.zone_id) · \(scene.me.yen) Yên")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(NsoPalette.creamText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if !scene.waypoints.isEmpty {
                        NsoCloudButton(title: "Qua Map", selected: false, textColor: .cyan, fontSize: 9.5, height: 20) {
                            bridge.viewerControl("waypoint")
                        }
                    }
                    NsoCloudButton(title: "Khu \(scene.zone_id)", selected: false, fontSize: 9.5, height: 20) {
                        bridge.viewerControl("zones")
                        showZoneSheet = true
                    }
                    NsoCloudButton(title: "Xoay Ngang", selected: true, fontSize: 9.5, height: 20) {
                        NsoOrientationHelper.setLandscape(true)
                    }
                }

                // Authentic D-Pad + Potions (Left) & Focus + 5 Skills + Big Cloud Attack (Right)
                HStack(alignment: .bottom, spacing: 4) {
                    dpadAndPotionsCluster(scene: scene, compact: true)
                    Spacer(minLength: 2)
                    skillsAndBigAttackCluster(scene: scene, compact: true)
                }
                .padding(.bottom, max(2, safeBottom - 4))
            }
        }
    }

    // MARK: - Authentic `gold_1_kojin.png` 4-Arrow D-Pad Cluster (`hd/button.png` + `hd/arrow.png`) + Potions

    private func dpadAndPotionsCluster(scene: ViewerSceneModel, compact: Bool) -> some View {
        let btnW: CGFloat = compact ? 34 : 36
        let clusterW: CGFloat = compact ? 104 : 112
        let clusterH: CGFloat = compact ? 74 : 80

        return HStack(alignment: .bottom, spacing: 5) {
            // Exact `gold_1_kojin.png` Triangle Arrow Cluster (+ center-bottom Down arrow for dropping through platforms!)
            ZStack {
                // UP / Double-Jump (Khinh công) at top-center
                dpadVisual(angleDeg: -90, pressed: isUpHeld, size: btnW)
                    .position(x: clusterW * 0.5, y: btnW * 0.48)
                // LEFT at bottom-left
                dpadVisual(angleDeg: 180, pressed: isLeftHeld, size: btnW)
                    .position(x: btnW * 0.5, y: clusterH - btnW * 0.48)
                // DOWN (drop platform) at bottom-center
                dpadVisual(angleDeg: 90, pressed: isDownHeld, size: btnW * 0.84)
                    .position(x: clusterW * 0.5, y: clusterH - btnW * 0.44)
                // RIGHT at bottom-right
                dpadVisual(angleDeg: 0, pressed: isRightHeld, size: btnW)
                    .position(x: clusterW - btnW * 0.5, y: clusterH - btnW * 0.48)
            }
            .frame(width: clusterW, height: clusterH)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let lx = val.location.x
                        let ly = val.location.y
                        let wantUp = ly < clusterH * 0.45 && lx > clusterW * 0.22 && lx < clusterW * 0.78
                        let wantLeft = lx < clusterW * 0.36 && ly >= clusterH * 0.30
                        let wantRight = lx > clusterW * 0.64 && ly >= clusterH * 0.30
                        let wantDown = !wantUp && !wantLeft && !wantRight && ly >= clusterH * 0.52

                        isUpHeld = wantUp
                        isLeftHeld = wantLeft
                        isRightHeld = wantRight
                        isDownHeld = wantDown

                        let newDir: Int8 = wantLeft ? -1 : (wantRight ? 1 : 0)
                        let fireJump = wantUp && !dpadJumpTriggered
                        if !wantUp { dpadJumpTriggered = false }
                        if fireJump { dpadJumpTriggered = true }

                        if newDir != activeDir || fireJump || wantDown {
                            activeDir = newDir
                            bridge.setInput(dir: newDir, jump: fireJump, down: wantDown)
                        }
                    }
                    .onEnded { _ in
                        isUpHeld = false
                        isLeftHeld = false
                        isRightHeld = false
                        isDownHeld = false
                        dpadJumpTriggered = false
                        activeDir = 0
                        bridge.setInput(dir: 0, jump: false, down: false)
                    }
            )

            // Real HP/MP Potions (`hd/button.png` + `hd/hpp.png` / `hd/mpp.png`)
            if !scene.preview {
                VStack(spacing: 4) {
                    Button { bridge.viewerControl("use_hp_pot") } label: {
                        nsoRoundHudIcon(iconName: "hpp", badge: scene.me.hp_pots > 0 ? "\(scene.me.hp_pots)" : nil, pressed: false, size: compact ? 31 : 33)
                    }
                    Button { bridge.viewerControl("use_mp_pot") } label: {
                        nsoRoundHudIcon(iconName: "mpp", badge: scene.me.mp_pots > 0 ? "\(scene.me.mp_pots)" : nil, pressed: false, size: compact ? 31 : 33)
                    }
                }
            }
        }
    }

    private func dpadVisual(angleDeg: Double, pressed: Bool, size: CGFloat) -> some View {
        ZStack {
            if let btn = NsoAssetCache.shared.uiImage(subdir: "hd", name: pressed ? "button2" : "button") {
                Image(uiImage: btn).interpolation(.none).resizable().frame(width: size, height: size)
            }
            if let arr = NsoAssetCache.shared.uiImage(subdir: "hd", name: pressed ? "arrow2" : "arrow") {
                Image(uiImage: arr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: size * 0.39, height: size * 0.48)
                    .rotationEffect(.degrees(angleDeg))
            }
        }
    }

    // MARK: - Right-Side Focus + 5 Skill Slots + `hd/btnlBig0.png` Cloud Attack Cluster

    private func skillsAndBigAttackCluster(scene: ViewerSceneModel, compact: Bool) -> some View {
        let skillD: CGFloat = compact ? 27 : 30
        let bigD: CGFloat = compact ? 50 : 57

        return VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 5) {
                if !compact && !scene.waypoints.isEmpty {
                    NsoCloudButton(title: "Qua Map", selected: false, textColor: .cyan, fontSize: 9.5, height: 22) {
                        bridge.viewerControl("waypoint")
                    }
                }
                Button {
                    isFocusPressed = true
                    bridge.viewerControl("focus")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { isFocusPressed = false }
                } label: {
                    nsoRoundHudIcon(iconName: "focus", badge: nil, pressed: isFocusPressed, size: compact ? 31 : 33)
                }
            }

            HStack(alignment: .bottom, spacing: compact ? 3 : 4) {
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
                                Image(uiImage: realIcon).interpolation(.none).resizable().frame(width: skillD - 8, height: skillD - 8)
                            } else if let fallback = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big4", rect: skillIconRects[idx], cacheKey: "sk_\(idx)") {
                                Image(uiImage: fallback).interpolation(.none).resizable().frame(width: skillD - 8, height: skillD - 8)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(scene.me.sel_skill == idx ? Color.red : Color.clear, lineWidth: 1.5)
                        )
                    }
                }

                // Exact `gold_1_kojin.png` Big Cloud Attack Button (`hd/btnlBig0` <-> `hd/btnlBig1`)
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
                            Image(uiImage: realIcon).interpolation(.none).resizable().frame(width: bigD * 0.44, height: bigD * 0.44)
                        } else if let icon = NsoAssetCache.shared.cropUIImage(subdir: "img", sheet: "Big4", rect: skillIconRects[sIdx], cacheKey: "sk_\(sIdx)") {
                            Image(uiImage: icon).interpolation(.none).resizable().frame(width: bigD * 0.44, height: bigD * 0.44)
                        }
                    }
                }
            }
        }
    }

    private func nsoRoundHudIcon(iconName: String, badge: String?, pressed: Bool, size: CGFloat) -> some View {
        ZStack {
            if let btn = NsoAssetCache.shared.uiImage(subdir: "hd", name: pressed ? "button2" : "button") {
                Image(uiImage: btn).interpolation(.none).resizable().frame(width: size, height: size)
            }
            if let ic = NsoAssetCache.shared.uiImage(subdir: "hd", name: iconName) {
                Image(uiImage: ic).interpolation(.none).resizable().frame(width: size * 0.58, height: size * 0.58)
            }
            if let b = badge {
                Text(b)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 2)
                    .background(Color.black.opacity(0.75))
                    .cornerRadius(2)
                    .offset(x: size * 0.24, y: size * 0.28)
            }
        }
        .frame(width: size, height: size)
    }

    // MARK: - Authentic `gold_3_zmod_home.png` In-Game `VTninjaPro` Wooden Setup Modal

    private func inGameZModModal(scene: ViewerSceneModel, isPortrait: Bool) -> some View {
        NsoWoodPanel(titleBadge: "VTninjaPro", contentPadding: 9) {
            VStack(spacing: 6) {
                // Cloud Tabs (`Auto & Train` | `Tiện ích & Hiển thị`)
                HStack(spacing: 5) {
                    NsoCloudButton(title: "Train & Auto", selected: menuSubTab == 0, fontSize: 11, height: 25, expand: true) {
                        menuSubTab = 0
                    }
                    NsoCloudButton(title: "Khu · Túi · Màn hình", selected: menuSubTab == 1, fontSize: 11, height: 25, expand: true) {
                        menuSubTab = 1
                    }
                }

                if menuSubTab == 0 && !scene.preview {
                    NsoSectionHeader(title: "Thiết lập nhanh · \(scene.me.name.isEmpty ? scene.user : scene.me.name)")
                    inGameFlagSwitchRow("Tự tàn sát quái (ZTrainSetup)", bit: 0, flags: scene.cfg_flags)
                    inGameFlagSwitchRow("Tự bơm bình HP / MP", bit: 1, flags: scene.cfg_flags)
                    inGameFlagSwitchRow("Goback quay lại khi tử nạn", bit: 2, flags: scene.cfg_flags)
                    inGameFlagSwitchRow("Tự nhặt vật phẩm rơi", bit: 3, flags: scene.cfg_flags)
                    inGameFlagSwitchRow("Quạt tự Buff nhóm", bit: 6, flags: scene.cfg_flags)
                    inGameFlagSwitchRow("Hồi sinh tại chỗ", bit: 14, flags: scene.cfg_flags)
                } else {
                    NsoSectionHeader(title: "Bản đồ · Hành trang · Giao diện")
                    NsoEntryRow {
                        NsoOutlinedLabel(text: "Hành trang nhân vật (\(scene.bag.count) món)", size: 11.5, color: .white)
                        Spacer()
                        NsoCloudButton(title: "Mở Túi >", fontSize: 10.5, height: 23) {
                            showGameMenu = false
                            showBagSheet = true
                        }
                    }
                    NsoEntryRow {
                        NsoOutlinedLabel(text: scene.preview ? "Đổi bản đồ Offline" : "Đổi Khu (Hiện tại: K\(scene.zone_id))", size: 11.5, color: .white)
                        Spacer()
                        NsoCloudButton(title: scene.preview ? "Map #\(scene.map_id) >" : "Chọn Khu >", fontSize: 10.5, height: 23) {
                            showGameMenu = false
                            if scene.preview {
                                previewMapId = scene.map_id
                                showPreviewMapPicker = true
                            } else {
                                bridge.viewerControl("zones")
                                showZoneSheet = true
                            }
                        }
                    }
                    NsoEntryRow {
                        NsoAmberSwitch(isOn: $showVtHud)
                        NsoOutlinedLabel(text: "Hiện thông số vàng VTStatusHud", size: 11.5, color: .white)
                        Spacer()
                    }
                    NsoEntryRow {
                        NsoAmberSwitch(isOn: Binding(
                            get: { scene.gdl },
                            set: { _ in bridge.viewerControl("toggle_gdl") }
                        ))
                        NsoOutlinedLabel(text: "Chế độ Tối giảm dung lượng (GDL)", size: 11.5, color: .white)
                        Spacer()
                    }
                    NsoEntryRow {
                        let zName = zoomMode == 0 ? "Xa" : (zoomMode == 1 ? "Chuẩn 420x320" : "Gần")
                        NsoOutlinedLabel(text: "Góc nhìn Camera: \(zName)", size: 11.5, color: .white)
                        Spacer()
                        NsoCloudButton(title: "Đổi", fontSize: 10.5, height: 23) {
                            zoomMode = (zoomMode + 1) % 3
                        }
                    }
                    NsoEntryRow {
                        NsoOutlinedLabel(text: "Hướng màn hình", size: 11.5, color: .white)
                        Spacer()
                        NsoCloudButton(title: isPortrait ? "Xoay Ngang 420×320" : "Xoay Dọc", selected: true, fontSize: 10.5, height: 23) {
                            showGameMenu = false
                            NsoOrientationHelper.setLandscape(isPortrait)
                        }
                    }
                }

                // ZModForm 2-Button Cloud Footer (`Bật/Tắt Train` | `Đóng` + `Về QLTK`)
                HStack(spacing: 6) {
                    if scene.preview {
                        NsoCloudButton(title: "Vào Online Thật", selected: true, fontSize: 11.5, height: 28, expand: true) {
                            showGameMenu = false
                            bridge.viewerControl("exit_preview")
                            bridge.startAccount(scene.account_id)
                        }
                    } else {
                        NsoCloudButton(
                            title: scene.auto ? "Tắt Auto Tổng" : "Bật Auto Tổng",
                            selected: scene.auto,
                            fontSize: 11.5,
                            height: 28,
                            expand: true
                        ) {
                            bridge.toggleAuto(scene.account_id)
                            bridge.refreshViewer()
                        }
                    }
                    NsoCloudButton(title: "Về QLTK", selected: false, textColor: Color(red: 1.0, green: 0.55, blue: 0.45), fontSize: 11.5, height: 28) {
                        showGameMenu = false
                        bridge.closeViewer()
                    }
                    NsoCloudButton(title: "Đóng", selected: false, fontSize: 11.5, height: 28) {
                        showGameMenu = false
                    }
                }
            }
        }
        .frame(maxWidth: 345)
        .padding(.horizontal, 12)
    }

    private func inGameFlagSwitchRow(_ label: String, bit: Int32, flags: UInt32) -> some View {
        let isOn = (flags & (UInt32(1) << UInt32(bit))) != 0
        return NsoEntryRow {
            NsoAmberSwitch(isOn: Binding(
                get: { isOn },
                set: { _ in bridge.viewerControl("toggle_flag", arg: bit) }
            ))
            NsoOutlinedLabel(text: label, size: 11.5, color: .white)
            Spacer()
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

    private func computeCamera(size: CGSize, scene: ViewerSceneModel, meX: CGFloat, meY: CGFloat, isPortrait: Bool) -> (zoom: CGFloat, camX: CGFloat, camY: CGFloat) {
        let zoom: CGFloat
        if !isPortrait {
            let targetVh: CGFloat = zoomMode == 2 ? 220.0 : (zoomMode == 0 ? 320.0 : 272.0)
            zoom = max(1.05, min(2.60, size.height / targetVh))
        } else {
            // In Portrait, the canvas sits ABOVE the dedicated wooden control deck, so we can use crisp ~300px logical width!
            let targetVw: CGFloat = zoomMode == 2 ? 248.0 : (zoomMode == 0 ? 372.0 : 304.0)
            zoom = max(1.00, min(2.25, size.width / targetVw))
        }

        let vw = size.width / zoom
        let vh = size.height / zoom
        let map = NsoAssetCache.shared.map(scene.map_id) ?? NsoAssetCache.shared.map(10)
        let mapPxW = CGFloat((map?.w ?? 80) * 24)
        let mapPxH = CGFloat((map?.h ?? 14) * 24)

        let camX: CGFloat = mapPxW <= vw
            ? (mapPxW - vw) * 0.5
            : max(0, min(mapPxW - vw, meX - vw * 0.46))

        // Since Portrait now has a dedicated bottom control deck BELOW the canvas, bottomReserve is 0 in both modes!
        let camY: CGFloat = mapPxH <= vh
            ? (mapPxH - vh)
            : max(0, min(mapPxH - vh, meY - vh * 0.62))
        return (zoom, camX, camY)
    }

    private func handleWorldTap(at pt: CGPoint, viewSize: CGSize, scene: ViewerSceneModel, isPortrait: Bool) {
        let (zoom, camX, camY) = computeCamera(size: viewSize, scene: scene, meX: CGFloat(scene.me.x), meY: CGFloat(scene.me.y), isPortrait: isPortrait)
        let wx = Int32(pt.x / zoom + camX)
        let wy = Int32(pt.y / zoom + camY)
        bridge.tapWorld(wx: wx, wy: wy)
    }

    // MARK: - Exact Class_ab.java Horizon-Anchored 4-Layer Parallax + Sky + Sun + Clouds

    private func drawNsoParallaxBackground(
        context: inout GraphicsContext,
        vw: CGFloat, vh: CGFloat,
        camX: CGFloat, bgId rawBgId: Int,
        mapBottomScreenY: CGFloat,
        now: TimeInterval, gdl: Bool, scale: CGFloat
    ) {
        let cache = NsoAssetCache.shared
        context.drawLayer { (bgCtx: inout GraphicsContext) in
            bgCtx.scaleBy(x: scale, y: scale)
            if gdl {
                bgCtx.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(Color.black))
                return
            }
            let bgId = max(0, min(NsoBgTables.layers.count - 1, rawBgId))
            bgCtx.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(NsoBgTables.skyColor(bgId)))

            // Sun / Moon (`bg/sun0.png`, `bg/sun1.png`)
            if bgId == 0 || bgId == 1 || bgId == 9 {
                if let sun = cache.swiftImage(subdir: "bg", name: "sun0") {
                    bgCtx.draw(sun, in: CGRect(x: vw * 0.72, y: 34, width: 37, height: 37))
                }
            } else if bgId == 2 {
                if let moon = cache.swiftImage(subdir: "bg", name: "sun1") {
                    bgCtx.draw(moon, in: CGRect(x: vw * 0.74, y: 32, width: 40, height: 38))
                }
            }

            // Drifting Clouds (`bg/cl0.png`, `cl1.png`, `cl2.png` — including sunset `bgId == 9` so sky is lively!)
            let cloudName: String? = (bgId == 0 || bgId == 1 || bgId == 6 || bgId == 7 || bgId == 9 || bgId == 11 || bgId == 12) ? "cl0"
                : (bgId == 2 ? "cl1" : ((bgId == 13 || bgId == 15) ? "cl2" : nil))
            if let cn = cloudName, let cui = cache.uiImage(subdir: "bg", name: cn), let cim = cache.swiftImage(subdir: "bg", name: cn) {
                let cw = cui.size.width
                let ch = cui.size.height
                let drift = CGFloat(now * 5.5)
                for ci in 0..<3 {
                    let span = vw + cw * 2
                    let rawX = (CGFloat(ci) * (span / 3.0) - drift - camX * 0.04).truncatingRemainder(dividingBy: span)
                    let cx = rawX < -cw ? rawX + span : rawX
                    let cy: CGFloat = 28.0 + CGFloat(ci % 2) * 28.0
                    bgCtx.draw(cim, in: CGRect(x: cx, y: cy, width: cw, height: ch))
                }
            }

            // Exact Class_ab.java 4-layer horizon stacking anchored to `horizonBaseY`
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

            let baseBottom = min(vh, mapBottomScreenY)
            let y0 = baseBottom - h0
            let y1 = y0 - h1
            let y2 = y1 - h2
            let y3 = y1 - h3 - 10
            let layerYs: [CGFloat] = [y0, y1, y2, y3]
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

    // MARK: - Complete Authentic MicroEmulator / NSOVTIDOL World & HUD Renderer (`gold_1_kojin.png` 1:1!)

    private func renderWorld(
        context: inout GraphicsContext,
        size: CGSize,
        now: TimeInterval,
        scene: ViewerSceneModel,
        safeTop: CGFloat,
        safeLeft: CGFloat,
        safeRight: CGFloat,
        isPortrait: Bool
    ) {
        let cache = NsoAssetCache.shared
        let mapData = cache.map(scene.map_id) ?? cache.map(10)
        let tid = max(1, min(5, scene.tile_id))
        let (meX, meY) = smoothedMePosition(scene: scene, now: now)
        let (zoom, camX, camY) = computeCamera(size: size, scene: scene, meX: meX, meY: meY, isPortrait: isPortrait)
        let vw = size.width / zoom
        let vh = size.height / zoom
        let mapBottomY = CGFloat((mapData?.h ?? 14) * 24) - camY
        let animTick = Int(now * 20.0)

        // 1. Parallax Sky + Horizon
        drawNsoParallaxBackground(
            context: &context,
            vw: vw, vh: vh,
            camX: camX, bgId: scene.bg_id,
            mapBottomScreenY: mapBottomY,
            now: now, gdl: scene.gdl, scale: zoom
        )

        // 2. World Layer (TileMap + Waterfalls + Entities + Foreground Water)
        context.drawLayer { (world: inout GraphicsContext) in
            world.scaleBy(x: zoom, y: zoom)
            guard let map = mapData else { return }

            let c0 = max(0, Int(floor(camX / 24)))
            let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24)))
            let r0 = max(0, Int(floor(camY / 24)))
            let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24)))

            // Pass 1: Terrain tiles + Waterfalls + Tree depth parallax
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
                            let rel = drawX - vw * 0.5
                            drawX = rel * (22.0 / 24.0) + vw * 0.5
                        }

                        if let tileIm = cache.tile(tileId: tid, index: v, dark: scene.gdl) {
                            world.draw(tileIm, in: CGRect(x: drawX, y: drawY, width: 24, height: 24))
                        }
                    }
                }
            }

            if mapBottomY < vh {
                world.fill(
                    Path(CGRect(x: 0, y: mapBottomY, width: vw, height: vh - mapBottomY + 4)),
                    with: .color(Color(red: 0.14, green: 0.08, blue: 0.04))
                )
            }

            // Pass 2: Waypoints (`u/wpt1.png`)
            for wp in scene.waypoints {
                let wx = CGFloat((wp.min_x + wp.max_x) / 2) - camX
                let wy = CGFloat(wp.max_y) - camY
                if let wpt = cache.swiftImage(subdir: "u", name: "wpt1") {
                    let bob = CGFloat(sin(now * 5.0) * 2.0)
                    world.draw(wpt, in: CGRect(x: wx - 12, y: wy - 26 + bob, width: 24, height: 22))
                }
            }

            // Real NPCs
            for npc in scene.npcs {
                drawEntityCharacter(
                    context: &world, x: CGFloat(npc.x) - camX, footY: CGFloat(npc.y) - camY + 2,
                    parts: npc.parts, cacheDir: scene.img_cache,
                    fallbackHead: (npc.tid % 2 == 0) ? 4 : 5, fallbackBody: 1, fallbackLeg: 2,
                    dir: 1, name: npc.name, nameColor: NsoPalette.yellowInput, bob: 0, spinAngle: 0, now: now
                )
            }

            // Real Dropped Items
            for item in scene.items {
                let ix = CGFloat(item.x) - camX
                let iy = CGFloat(item.y) - camY
                let pulse = CGFloat(sin(now * 6.0) * 1.8)
                if let ic = item.icon, let (im, sz) = cache.smallImageWithSize(ic, cacheDir: scene.img_cache, now: now) {
                    let iw = max(12, sz.width)
                    let ih = max(12, sz.height)
                    world.draw(im, in: CGRect(x: ix - iw / 2, y: iy - ih + pulse, width: iw, height: ih))
                } else {
                    world.fill(Path(ellipseIn: CGRect(x: ix - 5, y: iy - 10 + pulse, width: 10, height: 10)), with: .color(.yellow))
                }
                drawOutlinedText(context: &world, text: item.name, at: CGPoint(x: ix, y: iy - 16 + pulse), color: .yellow, size: 7.5)
            }

            // Real Alive Mobs (Exact `Class_ci.java:1082`: NO overlapping label soup — only target / Boss / Tinh Anh / Thủ Lĩnh draws Name + HP bar!)
            for mob in scene.mobs where mob.hp > 0 && mob.status != 0 {
                let isTarget = (mob.id == scene.target_mob_id)
                drawMob(
                    context: &world,
                    mob: mob,
                    mobCacheDir: scene.mob_cache,
                    x: CGFloat(mob.x) - camX,
                    footY: CGFloat(mob.y) - camY + 2,
                    now: now,
                    isTarget: isTarget
                )
            }

            // Real Other Players
            for p in scene.players {
                drawEntityCharacter(
                    context: &world, x: CGFloat(p.x) - camX, footY: CGFloat(p.y) - camY + 2,
                    parts: p.parts, cacheDir: scene.img_cache,
                    fallbackHead: abs(p.head) % 4, fallbackBody: 0, fallbackLeg: 0,
                    dir: p.dir, name: p.name, nameColor: NsoPalette.onlineGreen, bob: 0, spinAngle: 0, now: now
                )
            }

            // Real MyChar (with Lv.98 dynamic 3-frame animated SmallImages via `now`!)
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
            let runBob: CGFloat = scene.me.anim == 1 ? CGFloat(sin(now * 18.0) * 1.3) : (scene.me.anim == 4 ? -1.6 : 0)
            let spinDeg: Double = scene.me.anim == 6 ? (now * 720.0 * Double(scene.me.dir)) : 0
            drawEntityCharacter(
                context: &world, x: drawMeX, footY: drawMeY,
                parts: scene.me.parts, cacheDir: scene.img_cache,
                fallbackHead: abs(scene.me.head) % 4, fallbackBody: 0, fallbackLeg: scene.me.anim == 1 ? (1 + Int(now * 12) % 2) : 0,
                dir: scene.me.dir, name: scene.me.name.isEmpty ? scene.user : scene.me.name,
                nameColor: Color(red: 0.45, green: 0.96, blue: 1.0), bob: runBob, spinAngle: spinDeg, now: now
            )
            if scene.me.in_water {
                let wIdx = Int(now * 8.0) % 3
                if let ripple = cache.swiftImage(subdir: "e", name: "w\(wIdx)") {
                    world.draw(ripple, in: CGRect(x: drawMeX - 13, y: drawMeY - 6, width: 26, height: 6))
                }
            }

            // Pass 3: Foreground Animated Water Flow (`t/wts.png` / `t/wts1.png`)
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
                let col: Color = ft.heal ? Color(red: 0.3, green: 0.95, blue: 0.5) : NsoPalette.yellowInput
                drawOutlinedText(context: &world, text: ft.text, at: CGPoint(x: CGFloat(ft.x) - camX, y: CGFloat(ft.y) - camY), color: col, size: 10.5)
            }
        }

        // 3. EXACT `gold_1_kojin.png` Full-Width 10-Segment Green EXP Bar Across Very Top + `hd/topbar.png`!
        let hudY = max(2, safeTop - 2)
        let hudX = max(2, safeLeft)
        let fullExpW = size.width
        context.fill(Path(CGRect(x: 0, y: hudY, width: fullExpW, height: 4)), with: .color(Color(red: 0.22, green: 0.24, blue: 0.12)))
        let expPctVal = Double(scene.me.exp % 10000) / 100.0
        let expFill = fullExpW * CGFloat(max(0.0, min(1.0, expPctVal / 100.0)))
        context.fill(Path(CGRect(x: 0, y: hudY, width: expFill, height: 4)), with: .color(Color(red: 0.38, green: 0.84, blue: 0.14)))
        context.fill(Path(CGRect(x: 0, y: hudY + 3.2, width: fullExpW, height: 0.8)), with: .color(Color.black.opacity(0.75)))
        for seg in 1..<10 {
            context.fill(Path(CGRect(x: fullExpW * CGFloat(seg) / 10.0, y: hudY, width: 1, height: 4)), with: .color(Color.black.opacity(0.65)))
        }

        if let topbar = cache.swiftImage(subdir: "hd", name: "topbar") {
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

            // Exact `gold_1_kojin.png`: `98` in yellow + `0.00%` in crisp white inside medallion!
            drawOutlinedText(context: &context, text: "\(scene.me.lv)", at: CGPoint(x: hudX + 25, y: ty + 15), color: NsoPalette.yellowInput, size: 12)
            drawOutlinedText(context: &context, text: String(format: "%.2f%%", expPctVal), at: CGPoint(x: hudX + 25, y: ty + 28), color: .white, size: 7.5)
            drawOutlinedText(context: &context, text: "\(scene.me.hp)", at: CGPoint(x: hudX + 92, y: ty + 11.5), color: .white, size: 8)
            drawOutlinedText(context: &context, text: "\(scene.me.mp)", at: CGPoint(x: hudX + 79, y: ty + 26.5), color: .white, size: 7.5)
        }

        // 4. EXACT `gold_1_kojin.png` Left-Middle Yellow `VTStatusHud` Telemetry Block (tap topbar to show/hide!)
        if showVtHud {
            let vy = hudY + 62
            let vx = hudX + 4
            let taCount = scene.mobs.filter { $0.hp > 0 && $0.lvl_boss == 1 }.count
            let tlCount = scene.mobs.filter { $0.hp > 0 && ($0.lvl_boss >= 2 || $0.is_boss) }.count
            let aliveMobs = scene.mobs.filter { $0.hp > 0 }.count
            let tsOn = (scene.cfg_flags & 1) != 0 ? "Bật" : "Tắt"
            let nhOn = (scene.cfg_flags & 8) != 0 ? "Bật" : "Tắt"
            let gbOn = (scene.cfg_flags & 4) != 0 ? "Bật" : "Tắt"
            let lines: [String] = [
                "\(scene.map_name) [\(scene.map_id)] · K\(scene.zone_id) · Ping \(max(0, scene.ping))ms",
                "Auto: \(scene.auto ? "Bật" : "Tắt") · Tàn sát: \(tsOn) · Nhặt: \(nhOn) · Goback: \(gbOn)",
                "Quái/TA/TL: \(aliveMobs)/\(taCount)/\(tlCount) · Đã hạ: \(scene.me.kills)",
                "Hành trang: \(scene.bag.count) ô · Yên: \(scene.me.yen) · Xu: \(scene.me.xu)"
            ]
            for (li, ln) in lines.enumerated() {
                drawOutlinedText(
                    context: &context,
                    text: ln,
                    at: CGPoint(x: vx, y: vy + CGFloat(li) * 12.5),
                    color: NsoPalette.yellowInput,
                    size: 9,
                    anchor: .leading
                )
            }
        }

        // 5. EXACT `gold_1_kojin.png` Top-Right `hd/mapborder.png` Minimap with `ID map`, `Khu`, `XY` Overlaid Inside!
        if let mapBorder = cache.swiftImage(subdir: "hd", name: "mapborder"), let map = mapData {
            let boxW: CGFloat = 78
            let boxH: CGFloat = 52
            let mx = size.width - boxW - max(4, safeRight)
            let my = hudY + 4
            let inner = CGRect(x: mx + 3, y: my + 3, width: boxW - 6, height: boxH - 6)
            context.fill(Path(inner), with: .color(Color.black.opacity(0.86)))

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
            let px = inner.minX + max(2, min(inner.width - 3, (meX / mapPxW) * inner.width))
            let py = inner.minY + max(2, min(inner.height - 3, (meY / mapPxH) * inner.height))
            context.fill(Path(CGRect(x: px - 2.5, y: py - 2.5, width: 5, height: 5)), with: .color(.white))
            context.fill(Path(CGRect(x: px - 1.5, y: py - 1.5, width: 3, height: 3)), with: .color(.red))

            context.draw(mapBorder, in: CGRect(x: mx, y: my, width: boxW, height: boxH))

            // Exact `gold_1_kojin.png` yellow `ID map / Khu / XY` overlaid inside minimap!
            drawOutlinedText(context: &context, text: "ID map: \(scene.map_id)", at: CGPoint(x: mx + 5, y: my + 10), color: NsoPalette.yellowInput, size: 8, anchor: .leading)
            drawOutlinedText(context: &context, text: "Khu: \(scene.zone_id)", at: CGPoint(x: mx + 5, y: my + 21), color: NsoPalette.yellowInput, size: 8, anchor: .leading)
            drawOutlinedText(context: &context, text: "XY: \(Int(meX)), \(Int(meY))", at: CGPoint(x: mx + 5, y: my + 32), color: NsoPalette.yellowInput, size: 7.5, anchor: .leading)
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
        flip: Bool,
        now: TimeInterval
    ) {
        guard let sr = sr, let (im, sz) = NsoAssetCache.shared.smallImageWithSize(sr, cacheDir: cacheDir, now: now) else { return }
        let w = max(6, sz.width)
        let h = max(6, sz.height)
        let drawX = flip ? (x - CGFloat(sr.dx) - w) : (x + CGFloat(sr.dx))
        let drawY = footY + CGFloat(sr.dy) + bob
        drawFlipped(&context, image: im, rect: CGRect(x: drawX, y: drawY, width: w, height: h), flip: flip)
    }

    private func drawCharacterSprites(
        _ context: inout GraphicsContext, x: CGFloat, footY: CGFloat,
        parts: PartSetModel?, cacheDir: String,
        fallbackHead: Int, fallbackBody: Int, fallbackLeg: Int,
        flip: Bool, bob: CGFloat, now: TimeInterval
    ) {
        let cache = NsoAssetCache.shared
        // Resolve each slot independently so if head/body is in Big0..4 while weapon is downloading via -28/-115, each available real part renders immediately!
        let hasRealLeg  = parts?.l != nil && cache.smallImageWithSize(parts!.l!, cacheDir: cacheDir, now: now) != nil
        let hasRealBody = parts?.b != nil && cache.smallImageWithSize(parts!.b!, cacheDir: cacheDir, now: now) != nil
        let hasRealHead = parts?.h != nil && cache.smallImageWithSize(parts!.h!, cacheDir: cacheDir, now: now) != nil

        let lI = abs(fallbackLeg) % legRects.count
        let bI = abs(fallbackBody) % bodyRects.count
        let hI = abs(fallbackHead) % headRects.count
        let lR = legRects[lI]; let bR = bodyRects[bI]; let hR = headRects[hI]

        if hasRealLeg {
            drawPartRect(&context, sr: parts?.l, cacheDir: cacheDir, x: x, footY: footY, bob: 0, flip: flip, now: now)
        } else if let leg = cache.crop(subdir: "img", sheet: "Big3", rect: lR, cacheKey: "leg_\(lI)") {
            drawFlipped(&context, image: leg, rect: CGRect(x: x - lR.width / 2, y: footY - lR.height, width: lR.width, height: lR.height), flip: flip)
        }

        if hasRealBody {
            drawPartRect(&context, sr: parts?.b, cacheDir: cacheDir, x: x, footY: footY, bob: bob * 0.4, flip: flip, now: now)
        } else if let body = cache.crop(subdir: "img", sheet: "Big3", rect: bR, cacheKey: "body_\(bI)") {
            drawFlipped(&context, image: body, rect: CGRect(x: x - bR.width / 2, y: footY - lR.height - bR.height + 4 + bob, width: bR.width, height: bR.height), flip: flip)
        }

        if hasRealHead {
            drawPartRect(&context, sr: parts?.h, cacheDir: cacheDir, x: x, footY: footY, bob: bob * 0.5, flip: flip, now: now)
        } else if let head = cache.crop(subdir: "img", sheet: "Big0", rect: hR, cacheKey: "head_\(hI)") {
            drawFlipped(&context, image: head, rect: CGRect(x: x - hR.width / 2, y: footY - lR.height - bR.height - hR.height + 7 + bob, width: hR.width, height: hR.height), flip: flip)
        }

        if parts?.w != nil {
            drawPartRect(&context, sr: parts?.w, cacheDir: cacheDir, x: x, footY: footY, bob: bob * 0.4, flip: flip, now: now)
        }
    }

    private func drawEntityCharacter(
        context: inout GraphicsContext, x: CGFloat, footY: CGFloat,
        parts: PartSetModel?, cacheDir: String,
        fallbackHead: Int, fallbackBody: Int, fallbackLeg: Int,
        dir: Int, name: String, nameColor: Color, bob: CGFloat, spinAngle: Double, now: TimeInterval
    ) {
        let flip = dir < 0
        context.fill(Path(ellipseIn: CGRect(x: x - 11, y: footY - 4, width: 22, height: 6)), with: .color(Color.black.opacity(0.42)))

        if abs(spinAngle) > 1.0 {
            context.drawLayer { (spinCtx: inout GraphicsContext) in
                spinCtx.translateBy(x: x, y: footY - 22)
                spinCtx.rotate(by: .degrees(spinAngle))
                spinCtx.translateBy(x: -x, y: -(footY - 22))
                drawCharacterSprites(&spinCtx, x: x, footY: footY, parts: parts, cacheDir: cacheDir, fallbackHead: fallbackHead, fallbackBody: fallbackBody, fallbackLeg: fallbackLeg, flip: flip, bob: bob, now: now)
            }
        } else {
            drawCharacterSprites(&context, x: x, footY: footY, parts: parts, cacheDir: cacheDir, fallbackHead: fallbackHead, fallbackBody: fallbackBody, fallbackLeg: fallbackLeg, flip: flip, bob: bob, now: now)
        }
        drawOutlinedText(context: &context, text: name, at: CGPoint(x: x, y: footY - 48 + bob), color: nameColor, size: 9.5)
    }

    // MARK: - Exact `Class_ci.java` Mob Renderer (Atlas Sub-Rects + Single-Frame PNGs + Target-Only HP Bar!)

    private func drawMob(
        context: inout GraphicsContext,
        mob: ViewerMobModel,
        mobCacheDir: String,
        x: CGFloat,
        footY: CGFloat,
        now: TimeInterval,
        isTarget: Bool
    ) {
        let cache = NsoAssetCache.shared
        let bounce = CGFloat(sin(now * 4.5 + Double(mob.id)) * 1.2)
        let animFrame = Int(now * 6.0 + Double(mob.id)) % 4

        var topY: CGFloat = footY - 34
        var drewReal = false

        // 1. Try `Class_ci.java:1037-1054` multi-part atlas sub-rects (`mob.f` cropped from `<tid>_0.png`)
        if let subRects = mob.f, !subRects.isEmpty {
            var minDrawY = footY
            var anyDrawn = false
            context.fill(Path(ellipseIn: CGRect(x: x - 14, y: footY - 4, width: 28, height: 6)), with: .color(Color.black.opacity(0.4)))
            for sr in subRects {
                if let partIm = cache.mobAtlasPart(tid: mob.tid, rect: sr, mobCacheDir: mobCacheDir, now: now) {
                    let dx = x + CGFloat(sr.dx)
                    let dy = footY + CGFloat(sr.dy) - 1 + bounce
                    context.draw(partIm, in: CGRect(x: dx, y: dy, width: CGFloat(sr.w), height: CGFloat(sr.h)))
                    if dy < minDrawY { minDrawY = dy }
                    anyDrawn = true
                }
            }
            if anyDrawn {
                topY = minDrawY - 4
                drewReal = true
            }
        }

        // 2. Otherwise draw direct server-downloaded `<tid>_<frame>.png` (`Class_ci.java:1027`)
        if !drewReal, let (mobIm, mobSz) = cache.mobFrame(tid: mob.tid, frame: animFrame, mobCacheDir: mobCacheDir, now: now) {
            let mw = max(18, min(96, mobSz.width))
            let mh = max(18, min(96, mobSz.height))
            context.fill(Path(ellipseIn: CGRect(x: x - mw * 0.38, y: footY - 4, width: mw * 0.76, height: 6)), with: .color(Color.black.opacity(0.4)))
            context.draw(mobIm, in: CGRect(x: x - mw * 0.5, y: footY - mh + bounce, width: mw, height: mh))
            topY = footY - mh - 4
            drewReal = true
        }

        // 3. Offline / pre-download fallback sprite (`del/9.png` & `del/5.png`)
        if !drewReal {
            let scale: CGFloat = mob.is_boss ? 0.92 : 0.58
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
            topY = footY - 50 * scale
        }

        // Exact `Class_ci.java:1082`: ONLY draw Name + HP Bar on Targeted Mob (`isTarget`) or Tinh Anh / Thủ Lĩnh / Boss!
        let isEliteOrBoss = mob.lvl_boss > 0 || mob.is_boss
        if isTarget || isEliteOrBoss {
            let prefix = mob.lvl_boss == 1 ? "[TA] " : (mob.lvl_boss >= 2 ? "[TL] " : (mob.is_boss ? "[Boss] " : ""))
            let lblColor: Color = mob.lvl_boss >= 2 || mob.is_boss ? .orange : (mob.lvl_boss == 1 ? .cyan : .white)
            drawOutlinedText(
                context: &context,
                text: "\(prefix)\(mob.name) Lv.\(mob.lv)",
                at: CGPoint(x: x, y: topY - 9),
                color: lblColor,
                size: 8.5
            )
            let hpRatio = max(0, min(1, CGFloat(mob.hp) / CGFloat(max(1, mob.max_hp))))
            let barW: CGFloat = isEliteOrBoss ? 48 : 38
            context.fill(Path(CGRect(x: x - barW / 2, y: topY - 3, width: barW, height: 4.5)), with: .color(.black))
            context.fill(Path(CGRect(x: x - barW / 2 + 1, y: topY - 2, width: (barW - 2) * hpRatio, height: 2.5)), with: .color(.red))
        }

        if isTarget, let focusIm = cache.swiftImage(subdir: "hd", name: "focus") {
            let arrowBob = CGFloat(sin(now * 8.0) * 2.5)
            context.draw(focusIm, in: CGRect(x: x - 9, y: topY - 28 + arrowBob, width: 18, height: 18))
        }
    }

    // MARK: - Authentic Wooden ZModForm Bag Sheet & Zone Sheet

    private var bagSheet: some View {
        ZStack {
            NsoPalette.screenBg.ignoresSafeArea()
            NsoWoodPanel(titleBadge: "Hành Trang Thật", contentPadding: 10) {
                let items = bridge.viewerScene?.bag ?? []
                let cacheDir = bridge.viewerScene?.img_cache ?? ""
                VStack(spacing: 8) {
                    if items.isEmpty {
                        Spacer()
                        NsoOutlinedLabel(text: "Túi đồ đang trống hoặc chưa mở hành trang.", size: 12, color: NsoPalette.mutedCream)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 5) {
                                ForEach(items) { item in
                                    NsoEntryRow {
                                        if let ic = item.icon, let ui = NsoAssetCache.shared.smallUIImage(ic, cacheDir: cacheDir) {
                                            Image(uiImage: ui).interpolation(.none).resizable().scaledToFit().frame(width: 26, height: 26)
                                        } else {
                                            RoundedRectangle(cornerRadius: 3).fill(NsoPalette.sectionFill).frame(width: 26, height: 26)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            NsoOutlinedLabel(text: item.name, size: 12, color: NsoPalette.yellowInput)
                                            Text("Ô #\(item.idx) · SL: \(item.qty)\(item.lock ? " · Khóa" : "")")
                                                .font(.system(size: 10))
                                                .foregroundColor(NsoPalette.creamText)
                                        }
                                        Spacer()
                                        NsoCloudButton(title: "Dùng", selected: true, fontSize: 10.5, height: 24) {
                                            bridge.viewerControl("use_item", arg: Int32(item.idx))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 29, expand: true) {
                        showBagSheet = false
                    }
                }
            }
            .padding(8)
        }
        .preferredColorScheme(.dark)
    }

    private var zoneSheet: some View {
        ZStack {
            NsoPalette.screenBg.ignoresSafeArea()
            NsoWoodPanel(titleBadge: "Đổi Khu Vực", contentPadding: 10) {
                let zones = bridge.viewerScene?.zones ?? []
                let cols = [GridItem(.adaptive(minimum: 78), spacing: 6)]
                VStack(spacing: 8) {
                    ScrollView {
                        LazyVGrid(columns: cols, spacing: 6) {
                            if zones.isEmpty {
                                ForEach(0..<15, id: \.self) { z in
                                    NsoCloudButton(title: "Khu \(z)", selected: z == (bridge.viewerScene?.zone_id ?? -1), fontSize: 11.5, height: 28, expand: true) {
                                        bridge.viewerControl("change_zone", arg: Int32(z))
                                        showZoneSheet = false
                                    }
                                }
                            } else {
                                ForEach(zones) { z in
                                    let full = z.players >= z.max
                                    NsoCloudButton(
                                        title: "K\(z.id) (\(z.players)/\(z.max))",
                                        selected: z.id == (bridge.viewerScene?.zone_id ?? -1),
                                        textColor: full ? Color(red: 1.0, green: 0.45, blue: 0.40) : (z.players >= z.max - 5 ? .orange : .white),
                                        fontSize: 10.5,
                                        height: 28,
                                        expand: true
                                    ) {
                                        bridge.viewerControl("change_zone", arg: Int32(z.id))
                                        showZoneSheet = false
                                    }
                                }
                            }
                        }
                    }
                    NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 29, expand: true) {
                        showZoneSheet = false
                    }
                }
            }
            .padding(8)
        }
        .preferredColorScheme(.dark)
    }
}
