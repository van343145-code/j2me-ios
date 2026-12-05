import SwiftUI
import UIKit

// MARK: - Asset Cache (Crisp Pixel-Art nearest-neighbor from NSOVTIDOL.jar)

final class NsoAssetCache {
    static let shared = NsoAssetCache()
    private var uiImages: [String: UIImage] = [:]
    private var croppedUIImages: [String: UIImage] = [:]
    private var slicedImages: [String: Image] = [:]
    private var maps: [Int: (w: Int, h: Int, tiles: [UInt8])] = [:]

    func uiImage(_ name: String) -> UIImage? {
        if let c = uiImages[name] { return c }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "nso_assets"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        uiImages[name] = img
        return img
    }

    func swiftImage(_ name: String) -> Image? {
        let key = "full_\(name)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(name)?.cgImage else { return nil }
        let im = Image(decorative: cg, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return im
    }

    func crop(_ sheet: String, rect: CGRect, cacheKey: String) -> Image? {
        if let c = slicedImages[cacheKey] { return c }
        guard let cg = uiImage(sheet)?.cgImage,
              let sub = cg.cropping(to: rect) else { return nil }
        let im = Image(decorative: sub, scale: 1.0).interpolation(.none)
        slicedImages[cacheKey] = im
        return im
    }

    func cropUIImage(_ sheet: String, rect: CGRect, cacheKey: String) -> UIImage? {
        if let c = croppedUIImages[cacheKey] { return c }
        guard let cg = uiImage(sheet)?.cgImage,
              let sub = cg.cropping(to: rect) else { return nil }
        let out = UIImage(cgImage: sub)
        croppedUIImages[cacheKey] = out
        return out
    }

    func tile(sheet: String, index: Int) -> Image? {
        guard index > 0 else { return nil }
        let key = "tile_\(sheet)_\(index)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(sheet)?.cgImage else { return nil }
        let y = (index - 1) * 24
        guard y >= 0, y + 24 <= cg.height else { return nil }
        guard let sub = cg.cropping(to: CGRect(x: 0, y: y, width: 24, height: 24)) else { return nil }
        let im = Image(decorative: sub, scale: 1.0).interpolation(.none)
        slicedImages[key] = im
        return im
    }

    func map(_ mapId: Int) -> (w: Int, h: Int, tiles: [UInt8])? {
        if let cached = maps[mapId] { return cached }
        let url = Bundle.main.url(forResource: "\(mapId)", withExtension: nil, subdirectory: "nso_assets/maps")
            ?? Bundle.main.url(forResource: "map_\(mapId)", withExtension: "bin", subdirectory: "nso_assets")
        guard let finalUrl = url,
              let data = try? Data(contentsOf: finalUrl), data.count > 2 else { return nil }
        let w = Int(data[0])
        let h = Int(data[1])
        guard w > 0, h > 0, data.count >= 2 + w * h else { return nil }
        let entry = (w: w, h: h, tiles: Array(data[2..<(2 + w * h)]))
        maps[mapId] = entry
        return entry
    }
}

// MARK: - Fullscreen Responsive Real-Data GameViewScreen (NsoNST.Viewer + GameViewScreen architecture)

struct GameViewScreen: View {
    @ObservedObject var bridge: CoreBridge

    @State private var joystickOffset: CGSize = .zero
    @State private var lastMoveTick: Date = .distantPast
    @State private var showBagSheet = false
    @State private var showZoneSheet = false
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
            // Sleek Top Viewer Action Bar (matches GameViewScreen: < > Switch, Auto, GDL, Bag, Zone, Close)
            HStack(spacing: 6) {
                Button {
                    stepAccount(delta: -1, accounts: allAccs, currentId: scene?.account_id)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .disabled(allAccs.count <= 1)

                VStack(alignment: .leading, spacing: 1) {
                    Text(scene != nil ? (scene!.me.name.isEmpty ? scene!.user : scene!.me.name) : "Game Viewer")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if let s = scene {
                        Text("\(s.phase) · \(s.ping >= 0 ? "\(s.ping)ms" : "—") · RX \(s.rx)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }
                }

                Button {
                    stepAccount(delta: 1, accounts: allAccs, currentId: scene?.account_id)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .disabled(allAccs.count <= 1)

                Spacer(minLength: 2)

                if let s = scene {
                    Button(s.auto ? "Auto" : "Tay") {
                        bridge.toggleAuto(s.account_id)
                        bridge.refreshViewer()
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.borderedProminent)
                    .tint(s.auto ? Color.green : Color.gray)

                    Button("GDL") {
                        bridge.viewerControl("toggle_gdl")
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.bordered)
                    .tint(s.gdl ? Color.orange : Color.blue)

                    if s.phase == "IN_GAME" {
                        Button {
                            showBagSheet = true
                        } label: {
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
                switch s.phase {
                case "IN_GAME":
                    inGameViewport(scene: s)
                case "CHAR_SELECT":
                    charSelectScreen(scene: s)
                default:
                    connectionStatusScreen(scene: s)
                }
            } else {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Đang gắn kết vào phiên game...")
                        .foregroundColor(.white)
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
        .sheet(isPresented: $showBagSheet) {
            bagSheet
        }
        .sheet(isPresented: $showZoneSheet) {
            zoneSheet
        }
    }

    private func stepAccount(delta: Int, accounts: [AccountItemModel], currentId: UInt32?) {
        guard accounts.count > 1, let cid = currentId,
              let idx = accounts.firstIndex(where: { $0.id == cid }) else { return }
        let next = (idx + delta + accounts.count) % accounts.count
        bridge.openViewer(accountId: accounts[next].id)
    }

    // MARK: - Offline / Connecting / Auth / Error Screen (Zero Fake Data!)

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

            HStack(spacing: 12) {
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
                        Label("Dừng", systemImage: "stop.fill")
                            .font(.subheadline.bold())
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.red)
                }
            }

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

    // MARK: - Real Character Selection Screen (from CMD_NOT_MAP -28/-126)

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
                            Image(systemName: "person.fill")
                                .font(.title2)
                                .foregroundColor(.cyan)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.name)
                                    .font(.headline)
                                    .foregroundColor(.white)
                                Text("Phái: \(slot.sect.isEmpty ? "Chưa nhập học" : slot.sect) · Lv.\(slot.lv)")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }
                            Spacer()
                            Text("Vào game →")
                                .font(.caption.bold())
                                .foregroundColor(.green)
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

    // MARK: - Real In-Game Live World Viewport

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

                // Live NPC Dialog Overlay (when server sends CMD_NPC_CHAT / CMD_NPC_MENU_OPEN)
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
                if scene.me.hp <= 0 {
                    VStack(spacing: 10) {
                        Text("NHÂN VẬT ĐÃ TỬ NẠN")
                            .font(.headline).foregroundColor(.red)
                        HStack(spacing: 10) {
                            Button("Về làng") { bridge.viewerControl("revive_town") }
                                .buttonStyle(.borderedProminent)
                            Button("Hồi sinh tại chỗ") { bridge.viewerControl("revive_here") }
                                .buttonStyle(.bordered)
                                .tint(Color.orange)
                        }
                    }
                    .padding(14)
                    .background(Color.black.opacity(0.82))
                    .cornerRadius(12)
                }

                // Interactive Touch HUD Overlay
                VStack(spacing: 0) {
                    Spacer()

                    // Live Server & Map Chat Ticker
                    if let lastChat = scene.chat.last {
                        Text(lastChat)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.6))
                            .cornerRadius(6)
                            .padding(.bottom, 4)
                    }

                    HStack(alignment: .bottom, spacing: 8) {
                        // Left: Draggable Analog + Chat + Waypoint button
                        HStack(alignment: .bottom, spacing: 6) {
                            ZStack {
                                if let base = NsoAssetCache.shared.uiImage("analog1") {
                                    Image(uiImage: base).interpolation(.none).resizable().frame(width: 68, height: 68).opacity(0.84)
                                }
                                if let knob = NsoAssetCache.shared.uiImage("analog2") {
                                    Image(uiImage: knob).interpolation(.none).resizable().frame(width: 30, height: 30).offset(joystickOffset)
                                }
                            }
                            .frame(width: 72, height: 72)
                            .contentShape(Circle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let dx = max(-24, min(24, val.location.x - 36))
                                        let dy = max(-24, min(24, val.location.y - 36))
                                        joystickOffset = CGSize(width: dx, height: dy)
                                        let now = Date()
                                        if now.timeIntervalSince(lastMoveTick) >= 0.08 {
                                            lastMoveTick = now
                                            if dy < -12 { bridge.viewerControl("jump") }
                                            if dx < -6 { bridge.viewerControl("left") }
                                            else if dx > 6 { bridge.viewerControl("right") }
                                        }
                                    }
                                    .onEnded { _ in joystickOffset = .zero }
                            )

                            VStack(spacing: 6) {
                                if !scene.waypoints.isEmpty {
                                    Button("Qua Map") {
                                        bridge.viewerControl("waypoint")
                                    }
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                                    .background(Color.cyan.opacity(0.75))
                                    .foregroundColor(.black)
                                    .cornerRadius(5)
                                }
                                Button {
                                    showChatBar.toggle()
                                } label: {
                                    if let img = NsoAssetCache.shared.uiImage("chat") {
                                        Image(uiImage: img).interpolation(.none).resizable().frame(width: 28, height: 28)
                                    }
                                }
                            }
                            .padding(.bottom, 4)
                        }

                        Spacer(minLength: 4)

                        // Right: Focus + 5 Real Skill Slots + Big Attack Button
                        VStack(alignment: .trailing, spacing: 5) {
                            HStack(spacing: 6) {
                                Button {
                                    bridge.viewerControl("focus")
                                } label: {
                                    if let img = NsoAssetCache.shared.uiImage("focus") {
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
                                            if let slot = NsoAssetCache.shared.uiImage("skill") {
                                                Image(uiImage: slot).interpolation(.none).resizable().frame(width: 30, height: 30)
                                            }
                                            if let icon = NsoAssetCache.shared.cropUIImage("big4", rect: skillIconRects[idx], cacheKey: "sk_\(idx)") {
                                                Image(uiImage: icon).interpolation(.none).resizable().frame(width: 19, height: 19)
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
                                        if let big = NsoAssetCache.shared.uiImage("btnlBig0") {
                                            Image(uiImage: big).interpolation(.none).resizable().frame(width: 50, height: 50)
                                        }
                                        if let icon = NsoAssetCache.shared.cropUIImage("big4", rect: skillIconRects[abs(scene.me.sel_skill) % 5], cacheKey: "sk_\(abs(scene.me.sel_skill) % 5)") {
                                            Image(uiImage: icon).interpolation(.none).resizable().frame(width: 24, height: 24)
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

    private func renderWorld(context: inout GraphicsContext, size: CGSize, now: TimeInterval, scene: ViewerSceneModel) {
        let cache = NsoAssetCache.shared
        let mapData = cache.map(scene.map_id) ?? cache.map(10)
        let tid = max(1, min(5, scene.tile_id))
        let tileSheet = "t\(tid)"
        let (zoom, camX, camY) = computeCamera(size: size, scene: scene)
        let vw = size.width / zoom
        let vh = size.height / zoom

        context.drawLayer { (world: inout GraphicsContext) in
            world.scaleBy(x: zoom, y: zoom)
            guard let map = mapData else { return }

            // 1. Sky + 3-Layer Parallax (or GDL Dark Map)
            if scene.gdl {
                world.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(Color(red: 0.04, green: 0.05, blue: 0.08)))
            } else {
                let sky = Gradient(colors: [Color(red: 0.23, green: 0.57, blue: 0.90), Color(red: 0.62, green: 0.85, blue: 1.0)])
                world.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: vh)))
                let bgIdx = (scene.bg_id % 2 == 0) ? 0 : 2
                let layers: [(String, CGFloat, CGFloat)] = [
                    ("bg0\(bgIdx)", 0.12, vh * 0.14),
                    ("bg1\(bgIdx)", 0.25, vh * 0.34),
                    ("bg2\(bgIdx)", 0.40, vh * 0.42)
                ]
                for (bname, speed, by) in layers {
                    if let ui = cache.uiImage(bname), let im = cache.swiftImage(bname), ui.size.width > 0 {
                        let lw = ui.size.width
                        let lh = ui.size.height
                        let shift = -(camX * speed).truncatingRemainder(dividingBy: lw)
                        var bx = shift - lw
                        while bx < vw + lw {
                            world.draw(im, in: CGRect(x: bx, y: by, width: lw, height: lh))
                            bx += lw
                        }
                    }
                }
            }

            // 2. Real 24x24 TileMap
            let c0 = max(0, Int(floor(camX / 24)))
            let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24)))
            let r0 = max(0, Int(floor(camY / 24)))
            let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24)))
            if r0 <= r1 && c0 <= c1 {
                world.opacity = scene.gdl ? 0.38 : 1.0
                for r in r0...r1 {
                    let rowOff = r * map.w
                    for c in c0...c1 {
                        let v = Int(map.tiles[rowOff + c])
                        if v > 0, let tileIm = cache.tile(sheet: tileSheet, index: v) {
                            world.draw(tileIm, in: CGRect(x: CGFloat(c * 24) - camX, y: CGFloat(r * 24) - camY, width: 24, height: 24))
                        }
                    }
                }
                world.opacity = 1.0
            }

            // 3. Real Waypoints (Glowing Portals)
            for wp in scene.waypoints {
                let wx = CGFloat((wp.min_x + wp.max_x) / 2) - camX
                let wy = CGFloat(wp.max_y) - camY
                world.fill(Path(ellipseIn: CGRect(x: wx - 12, y: wy - 28, width: 24, height: 28)), with: .color(Color.cyan.opacity(0.35)))
                drawOutlinedText(context: &world, text: "Chuyển Map", at: CGPoint(x: wx, y: wy - 34), color: Color.cyan, size: 8)
            }

            // 4. Real NPCs
            for npc in scene.npcs {
                drawCharacter(
                    context: &world, x: CGFloat(npc.x) - camX, footY: CGFloat(npc.y) - camY + 2,
                    headIdx: (npc.tid % 2 == 0) ? 4 : 5, bodyIdx: 1, legIdx: 2, dir: 1,
                    name: "NPC #\(npc.tid)", nameColor: Color(red: 1.0, green: 0.90, blue: 0.40), bob: 0
                )
            }

            // 5. Real Dropped Items on Ground
            for item in scene.items {
                let ix = CGFloat(item.x) - camX
                let iy = CGFloat(item.y) - camY
                let pulse = CGFloat(sin(now * 6.0) * 2.0)
                world.fill(Path(ellipseIn: CGRect(x: ix - 6, y: iy - 12 + pulse, width: 12, height: 12)), with: .color(Color.yellow))
                drawOutlinedText(context: &world, text: "Item#\(item.tid)", at: CGPoint(x: ix, y: iy - 18 + pulse), color: Color.yellow, size: 8)
            }

            // 6. Real Alive Mobs / Bosses
            for mob in scene.mobs where mob.hp > 0 && mob.status != 0 {
                let isTarget = (mob.id == scene.target_mob_id)
                drawMob(context: &world, mob: mob, x: CGFloat(mob.x) - camX, footY: CGFloat(mob.y) - camY + 2, now: now, isTarget: isTarget)
            }

            // 7. Real Other Players in Map
            for p in scene.players {
                drawCharacter(
                    context: &world, x: CGFloat(p.x) - camX, footY: CGFloat(p.y) - camY + 2,
                    headIdx: abs(p.head) % 4, bodyIdx: 0, legIdx: 0, dir: p.dir,
                    name: "\(p.name) Lv.\(p.lv)", nameColor: Color(red: 0.65, green: 0.95, blue: 0.40), bob: 0
                )
            }

            // 8. Real MyChar
            drawCharacter(
                context: &world, x: CGFloat(scene.me.x) - camX, footY: CGFloat(scene.me.y) - camY + 2,
                headIdx: abs(scene.me.head) % 4, bodyIdx: 0, legIdx: 0, dir: scene.me.dir,
                name: scene.me.name.isEmpty ? scene.user : scene.me.name,
                nameColor: Color(red: 0.45, green: 0.98, blue: 1.0), bob: 0
            )

            // 9. Skill Effects & Floating Damage
            for fx in scene.effects {
                let fi = abs(fx.kind) % fxRects.count
                let r = fxRects[fi]
                if let im = cache.crop("big3", rect: r, cacheKey: "fx_\(fi)") {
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

        // 10. Crisp Real Topbar & Minimap HUD
        if let topbar = cache.swiftImage("topbar") {
            context.draw(topbar, in: CGRect(x: 6, y: 6, width: 141, height: 45))
            let hSafe = abs(scene.me.head) % 4
            if let headIm = cache.crop("big0", rect: headRects[hSafe], cacheKey: "head_\(hSafe)") {
                context.draw(headIm, in: CGRect(x: 15, y: 14, width: 22, height: 20))
            }
            let hpRatio = max(0, min(1, CGFloat(scene.me.hp) / CGFloat(max(1, scene.me.max_hp))))
            let mpRatio = max(0, min(1, CGFloat(scene.me.mp) / CGFloat(max(1, scene.me.max_mp))))
            context.fill(Path(CGRect(x: 60, y: 14, width: 74.0 * hpRatio, height: 8)), with: .color(Color(red: 0.85, green: 0.15, blue: 0.15)))
            context.fill(Path(CGRect(x: 60, y: 28, width: 52.0 * mpRatio, height: 7)), with: .color(Color(red: 0.15, green: 0.46, blue: 0.98)))
            drawOutlinedText(context: &context, text: "Lv.\(scene.me.lv)", at: CGPoint(x: 26, y: 48), color: Color.yellow, size: 10)
            drawOutlinedText(context: &context, text: "\(scene.me.hp)/\(scene.me.max_hp)", at: CGPoint(x: 97, y: 18), color: Color.white, size: 8)
        }

        if let mapBorder = cache.swiftImage("mapborder"), let map = mapData {
            let mx = size.width - 67
            let my: CGFloat = 6
            context.fill(Path(CGRect(x: mx + 3, y: my + 3, width: 55, height: 37)), with: .color(Color.black.opacity(0.75)))
            context.fill(Path(CGRect(x: mx + 5, y: my + 27, width: 51, height: 8)), with: .color(Color(red: 0.30, green: 0.66, blue: 0.38)))
            let mapPxW = max(1, CGFloat(map.w * 24))
            let pDotX = mx + 6 + max(0, min(48, (CGFloat(scene.me.x) / mapPxW) * 48))
            context.fill(Path(CGRect(x: pDotX, y: my + 24, width: 4, height: 4)), with: .color(.yellow))
            for m in scene.mobs where m.hp > 0 {
                let mDotX = mx + 6 + max(0, min(48, (CGFloat(m.x) / mapPxW) * 48))
                context.fill(Path(CGRect(x: mDotX, y: my + 24, width: 3, height: 3)), with: .color(.red))
            }
            context.draw(mapBorder, in: CGRect(x: mx, y: my, width: 61, height: 43))
            drawOutlinedText(context: &context, text: "\(scene.map_name) K\(scene.zone_id)", at: CGPoint(x: size.width - 8, y: 58), color: Color.yellow, size: 10, anchor: .trailing)
            drawOutlinedText(context: &context, text: "\(scene.me.yen) Yên · \(scene.me.xu) Xu", at: CGPoint(x: size.width - 8, y: 71), color: Color.white, size: 9, anchor: .trailing)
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

    private func drawCharacter(context: inout GraphicsContext, x: CGFloat, footY: CGFloat, headIdx: Int, bodyIdx: Int, legIdx: Int, dir: Int, name: String, nameColor: Color, bob: CGFloat) {
        let cache = NsoAssetCache.shared
        let hI = abs(headIdx) % headRects.count
        let bI = abs(bodyIdx) % bodyRects.count
        let lI = abs(legIdx) % legRects.count
        let hR = headRects[hI]; let bR = bodyRects[bI]; let lR = legRects[lI]
        let flip = dir < 0
        context.fill(Path(ellipseIn: CGRect(x: x - 11, y: footY - 4, width: 22, height: 6)), with: .color(Color.black.opacity(0.4)))
        if let leg = cache.crop("big3", rect: lR, cacheKey: "leg_\(lI)") {
            drawFlipped(&context, image: leg, rect: CGRect(x: x - lR.width / 2, y: footY - lR.height, width: lR.width, height: lR.height), flip: flip)
        }
        if let body = cache.crop("big3", rect: bR, cacheKey: "body_\(bI)") {
            drawFlipped(&context, image: body, rect: CGRect(x: x - bR.width / 2, y: footY - lR.height - bR.height + 4 + bob, width: bR.width, height: bR.height), flip: flip)
        }
        if let head = cache.crop("big0", rect: hR, cacheKey: "head_\(hI)") {
            drawFlipped(&context, image: head, rect: CGRect(x: x - hR.width / 2, y: footY - lR.height - bR.height - hR.height + 7 + bob, width: hR.width, height: hR.height), flip: flip)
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
            if let tail = cache.crop("del9", rect: tR, cacheKey: "d9t_\(tIdx)") {
                context.draw(tail, in: CGRect(x: x + 2 * scale, y: footY - (tR.height + 6) * scale + bounce, width: tR.width * scale, height: tR.height * scale))
            }
            if let body = cache.crop("del9", rect: bR, cacheKey: "d9b") {
                context.draw(body, in: CGRect(x: x - 16 * scale, y: footY - bR.height * scale + bounce, width: bR.width * scale, height: bR.height * scale))
            }
            if let head = cache.crop("del9", rect: hR, cacheKey: "d9hi") {
                context.draw(head, in: CGRect(x: x - 34 * scale, y: footY - (bR.height + hR.height - 12) * scale + bounce, width: hR.width * scale, height: hR.height * scale))
            }
        } else {
            let tIdx = Int(now * 6.0) % del5Tails.count
            let tR = del5Tails[tIdx]
            let bR = CGRect(x: 99, y: 0, width: 42, height: 37)
            let hR = CGRect(x: 85, y: 78, width: 28, height: 26)
            if let tail = cache.crop("del5", rect: tR, cacheKey: "d5t_\(tIdx)") {
                context.draw(tail, in: CGRect(x: x + 10 * scale, y: footY - (tR.height + 8) * scale + bounce, width: tR.width * scale, height: tR.height * scale))
            }
            if let body = cache.crop("del5", rect: bR, cacheKey: "d5b") {
                context.draw(body, in: CGRect(x: x - 20 * scale, y: footY - bR.height * scale + bounce, width: bR.width * scale, height: bR.height * scale))
            }
            if let head = cache.crop("del5", rect: hR, cacheKey: "d5hi") {
                context.draw(head, in: CGRect(x: x - 36 * scale, y: footY - (bR.height + 6) * scale + bounce, width: hR.width * scale, height: hR.height * scale))
            }
        }

        let topY = footY - 56 * scale
        drawOutlinedText(context: &context, text: "\(mob.is_boss ? "Boss" : "Quái") #\(mob.tid) Lv.\(mob.lv)", at: CGPoint(x: x, y: topY - 8), color: mob.is_boss ? Color.orange : Color.white, size: 9)
        let hpRatio = max(0, min(1, CGFloat(mob.hp) / CGFloat(max(1, mob.max_hp))))
        context.fill(Path(CGRect(x: x - 22, y: topY - 2, width: 44, height: 5)), with: .color(.black))
        context.fill(Path(CGRect(x: x - 21, y: topY - 1, width: 42 * hpRatio, height: 3)), with: .color(.red))

        if isTarget, let focusIm = cache.swiftImage("focus") {
            let arrowBob = CGFloat(sin(now * 8.0) * 3.0)
            context.draw(focusIm, in: CGRect(x: x - 9, y: topY - 28 + arrowBob, width: 18, height: 18))
        }
    }

    // MARK: - Real In-Game Bag Sheet & Zone Sheet

    private var bagSheet: some View {
        NavigationView {
            List {
                let items = bridge.viewerScene?.bag ?? []
                if items.isEmpty {
                    Text("Túi đồ đang trống hoặc chưa nhận dữ liệu từ server.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(items) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ô #\(item.idx) · Item Template #\(item.tid)")
                                    .font(.subheadline.bold())
                                Text("Số lượng: \(item.qty)\(item.lock ? " · Khóa" : "")")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showBagSheet = false }
                }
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showZoneSheet = false }
                }
            }
        }
    }
}
