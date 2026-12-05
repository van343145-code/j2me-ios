import SwiftUI
import UIKit

final class NsoAssetCache {
    static let shared = NsoAssetCache()
    private var uiImages: [String: UIImage] = [:]
    private var croppedUIImages: [String: UIImage] = [:]
    private var slicedImages: [String: Image] = [:]
    private var maps: [Int: (w: Int, h: Int, tiles: [UInt8])] = [:]

    func uiImage(_ name: String) -> UIImage? {
        if let cached = uiImages[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "nso_assets"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        uiImages[name] = img
        return img
    }

    func swiftImage(_ name: String) -> Image? {
        let key = "full_\(name)"
        if let c = slicedImages[key] { return c }
        guard let cg = uiImage(name)?.cgImage else { return nil }
        let im = Image(decorative: cg, scale: 1.0)
        slicedImages[key] = im
        return im
    }

    func crop(_ sheetName: String, rect: CGRect, cacheKey: String) -> Image? {
        if let c = slicedImages[cacheKey] { return c }
        guard let cg = uiImage(sheetName)?.cgImage,
              let sub = cg.cropping(to: rect) else { return nil }
        let im = Image(decorative: sub, scale: 1.0)
        slicedImages[cacheKey] = im
        return im
    }

    func cropUIImage(_ sheetName: String, rect: CGRect, cacheKey: String) -> UIImage? {
        if let c = croppedUIImages[cacheKey] { return c }
        guard let cg = uiImage(sheetName)?.cgImage,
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
        guard y + 24 <= cg.height else { return nil }
        guard let sub = cg.cropping(to: CGRect(x: 0, y: y, width: 24, height: 24)) else { return nil }
        let im = Image(decorative: sub, scale: 1.0)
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
        let tiles = Array(data[2..<(2 + w * h)])
        let entry = (w: w, h: h, tiles: tiles)
        maps[mapId] = entry
        return entry
    }
}

struct GameWindowView: View {
    @ObservedObject var bridge: CoreBridge
    @Binding var isFullscreen: Bool
    var availableHeight: CGFloat

    @State private var joystickOffset: CGSize = .zero
    @State private var showChatBar: Bool = false
    @State private var chatDraft: String = ""
    @State private var lastMoveStep: Date = .distantPast

    private let headRects: [CGRect] = [
        CGRect(x: 27,  y: 36,  width: 24, height: 22), // 0 blue spiky
        CGRect(x: 27,  y: 0,   width: 24, height: 19), // 1 female black
        CGRect(x: 27,  y: 81,  width: 24, height: 22), // 2 red headband
        CGRect(x: 29,  y: 124, width: 23, height: 16), // 3 straw hat
        CGRect(x: 232, y: 55,  width: 23, height: 25), // 4 master NPC
        CGRect(x: 231, y: 191, width: 24, height: 26)  // 5 farmer NPC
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
        CGRect(x: 114, y: 99,  width: 29, height: 33), // 0 crescent
        CGRect(x: 160, y: 81,  width: 27, height: 26), // 1 ice
        CGRect(x: 113, y: 131, width: 28, height: 24), // 2 fire
        CGRect(x: 0,   y: 25,  width: 32, height: 33), // 3 tornado
        CGRect(x: 211, y: 19,  width: 33, height: 33)  // 4 chakra buff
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
        let snap = bridge.snapshot
        let current = snap?.accounts.first(where: { $0.id == snap?.viewed_id })

        VStack(spacing: 0) {
            // Compact Responsive Window Header (never overflows on 375pt iPhone)
            HStack(spacing: 6) {
                if let a = current {
                    Menu {
                        ForEach(snap?.accounts ?? []) { acc in
                            Button("#\(acc.id) \(acc.user) (\(acc.map_name))") {
                                bridge.setViewed(acc.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(a.state == "ONLINE_TCP" ? Color.green : Color.blue)
                                .frame(width: 7, height: 7)
                            Text("#\(a.id) \(a.char)")
                                .font(.caption.bold())
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(UIColor.tertiarySystemBackground))
                        .cornerRadius(7)
                    }

                    Text(a.state == "ONLINE_TCP" ? "TCP" : "SIM")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(a.state == "ONLINE_TCP" ? Color.green.opacity(0.2) : Color.orange.opacity(0.2))
                        .foregroundColor(a.state == "ONLINE_TCP" ? Color.green : Color.orange)
                        .cornerRadius(4)
                }

                Spacer(minLength: 4)

                Button {
                    bridge.darkMapMode.toggle()
                } label: {
                    Image(systemName: bridge.darkMapMode ? "sun.max.fill" : "moon.fill")
                        .font(.caption)
                }
                .buttonStyle(.bordered)

                Button {
                    isFullscreen.toggle()
                } label: {
                    Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.caption)
                }
                .buttonStyle(.bordered)

                Button("Ẩn") {
                    isFullscreen = false
                    bridge.setViewed(0)
                }
                .font(.caption.bold())
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(UIColor.secondarySystemBackground))

            // Authentic Java NSO Game Viewport + Interactive Real Touch HUD Overlay
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    Canvas { context, size in
                        context.interpolation = .none
                        guard let s = snap, let a = current else { return }
                        renderGameWorld(
                            context: &context,
                            size: size,
                            now: timeline.date.timeIntervalSince1970,
                            snap: s,
                            account: a
                        )
                    }
                }
                .background(Color.black)

                // Interactive Native Touch HUD Overlay (Analog + 5 Skills + Attack + HP/MP + Focus + Chat)
                if let a = current {
                    VStack(spacing: 0) {
                        Spacer()

                        // Chat / Server message ticker bar
                        if let chat = snap?.viewed_chat, !chat.isEmpty {
                            Text(chat)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.55))
                                .cornerRadius(6)
                                .padding(.bottom, 4)
                        }

                        // Bottom Real Java Touch Controls
                        HStack(alignment: .bottom, spacing: 6) {
                            // Bottom-Left: Real Draggable Analog Stick + Chat Button
                            HStack(alignment: .bottom, spacing: 6) {
                                ZStack {
                                    if let base = NsoAssetCache.shared.uiImage("analog1") {
                                        Image(uiImage: base)
                                            .interpolation(.none)
                                            .resizable()
                                            .frame(width: 64, height: 64)
                                            .opacity(0.82)
                                    }
                                    if let knob = NsoAssetCache.shared.uiImage("analog2") {
                                        Image(uiImage: knob)
                                            .interpolation(.none)
                                            .resizable()
                                            .frame(width: 28, height: 28)
                                            .offset(joystickOffset)
                                    }
                                }
                                .frame(width: 68, height: 68)
                                .contentShape(Circle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { val in
                                            let dx = max(-22, min(22, val.location.x - 34))
                                            let dy = max(-22, min(22, val.location.y - 34))
                                            joystickOffset = CGSize(width: dx, height: dy)
                                            let now = Date()
                                            if now.timeIntervalSince(lastMoveStep) >= 0.08 {
                                                lastMoveStep = now
                                                if dy < -12 { bridge.control("jump") }
                                                if dx < -6 { bridge.control("left") }
                                                else if dx > 6 { bridge.control("right") }
                                            }
                                        }
                                        .onEnded { _ in
                                            joystickOffset = .zero
                                        }
                                )

                                Button {
                                    showChatBar.toggle()
                                } label: {
                                    if let chatImg = NsoAssetCache.shared.uiImage("chat") {
                                        Image(uiImage: chatImg)
                                            .interpolation(.none)
                                            .resizable()
                                            .frame(width: 28, height: 28)
                                    } else {
                                        Image(systemName: "bubble.left.fill")
                                    }
                                }
                                .padding(.bottom, 4)
                            }

                            Spacer(minLength: 4)

                            // Bottom-Right: 5 Real Skill Icons + HP/MP Pots + Focus + Big Attack Button
                            VStack(alignment: .trailing, spacing: 4) {
                                HStack(spacing: 6) {
                                    Button { bridge.control("hp_pot") } label: {
                                        if let img = NsoAssetCache.shared.uiImage("hpp") {
                                            Image(uiImage: img).interpolation(.none).resizable().frame(width: 24, height: 24)
                                        }
                                    }
                                    Button { bridge.control("mp_pot") } label: {
                                        if let img = NsoAssetCache.shared.uiImage("mpp") {
                                            Image(uiImage: img).interpolation(.none).resizable().frame(width: 24, height: 24)
                                        }
                                    }
                                    Button { bridge.control("focus") } label: {
                                        if let img = NsoAssetCache.shared.uiImage("focus") {
                                            Image(uiImage: img).interpolation(.none).resizable().frame(width: 24, height: 24)
                                        }
                                    }
                                    Button { bridge.control("zone") } label: {
                                        Text("K\(a.zone)")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundColor(.yellow)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 4)
                                            .background(Color.black.opacity(0.65))
                                            .cornerRadius(5)
                                    }
                                }

                                HStack(alignment: .bottom, spacing: 4) {
                                    ForEach(0..<5, id: \.self) { idx in
                                        Button {
                                            bridge.control("skill", arg: Int32(idx))
                                        } label: {
                                            ZStack {
                                                if let slot = NsoAssetCache.shared.uiImage("skill") {
                                                    Image(uiImage: slot).interpolation(.none).resizable().frame(width: 28, height: 28)
                                                }
                                                if let icon = NsoAssetCache.shared.cropUIImage("big4", rect: skillIconRects[idx], cacheKey: "sk_\(idx)") {
                                                    Image(uiImage: icon).interpolation(.none).resizable().frame(width: 18, height: 18)
                                                }
                                            }
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .stroke(a.sel_skill == idx ? Color.yellow : Color.clear, lineWidth: 1.5)
                                            )
                                        }
                                    }

                                    Button {
                                        bridge.control("skill", arg: Int32(a.sel_skill))
                                    } label: {
                                        let skIdx = abs(a.sel_skill) % 5
                                        ZStack {
                                            if let big = NsoAssetCache.shared.uiImage("btnlBig0") {
                                                Image(uiImage: big).interpolation(.none).resizable().frame(width: 48, height: 48)
                                            }
                                            if let icon = NsoAssetCache.shared.cropUIImage("big4", rect: skillIconRects[skIdx], cacheKey: "sk_\(skIdx)") {
                                                Image(uiImage: icon).interpolation(.none).resizable().frame(width: 24, height: 24)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                    }
                }
            }
            .frame(height: availableHeight)
            .clipped()

            // Optional Quick In-Game Chat Input Bar
            if showChatBar, let a = current {
                HStack(spacing: 6) {
                    TextField("Nhập chat trong map...", text: $chatDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("Gửi") {
                        bridge.sendChat(id: a.id, text: chatDraft)
                        chatDraft = ""
                        showChatBar = false
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(UIColor.secondarySystemBackground))
            }
        }
        .overlay(
            Rectangle().frame(height: 2).foregroundColor(.blue),
            alignment: .bottom
        )
    }

    // MARK: - Authentic Multi-Layer Java NSO World Renderer
    private func renderGameWorld(
        context: inout GraphicsContext,
        size: CGSize,
        now: TimeInterval,
        snap: CoreSnapshot,
        account: AccountModel
    ) {
        let cache = NsoAssetCache.shared
        let mapData = cache.map(account.map_id) ?? cache.map(10)
        let tid = max(1, min(5, snap.viewed_tile_id))
        let tileSheet = "t\(tid)"

        // Smart pixel-art zoom automatically matched to phone screen resolution!
        let zoom = max(1.15, min(1.85, size.width / 295.0))
        let vw = size.width / zoom
        let vh = size.height / zoom

        // Draw World Layer at crisp zoomed pixel-art coordinates
        context.drawLayer { world in
            world.interpolation = .none
            world.scaleBy(x: zoom, y: zoom)

            guard let map = mapData else { return }
            let mapPxW = CGFloat(map.w * 24)
            let mapPxH = CGFloat(map.h * 24)
            let camX: CGFloat = mapPxW <= vw
                ? (mapPxW - vw) * 0.5
                : max(0, min(mapPxW - vw, CGFloat(account.x) - vw * 0.46))
            let camY: CGFloat = mapPxH <= vh
                ? (mapPxH - vh)
                : max(0, min(mapPxH - vh, CGFloat(account.y) - vh * 0.68))

            // 1. Sky + Real 3-Layer Parallax Backgrounds (bg0, bg1, bg2)
            if bridge.darkMapMode {
                world.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(Color(red: 0.04, green: 0.05, blue: 0.08)))
            } else {
                let sky = Gradient(colors: [Color(red: 0.23, green: 0.57, blue: 0.90), Color(red: 0.62, green: 0.85, blue: 1.0)])
                world.fill(
                    Path(CGRect(x: 0, y: 0, width: vw, height: vh)),
                    with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: vh))
                )
                let bgIdx = (account.map_id == 22) ? 2 : 0
                let bgLayers: [(String, CGFloat, CGFloat)] = [
                    ("bg0\(bgIdx)", 0.12, vh * 0.16),
                    ("bg1\(bgIdx)", 0.25, vh * 0.36),
                    ("bg2\(bgIdx)", 0.40, vh * 0.44)
                ]
                for (bname, speed, by) in bgLayers {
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

            // 2. Real 24x24 NSO TileMap
            let c0 = max(0, Int(floor(camX / 24)))
            let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24)))
            let r0 = max(0, Int(floor(camY / 24)))
            let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24)))
            if r0 <= r1 && c0 <= c1 {
                world.opacity = bridge.darkMapMode ? 0.42 : 1.0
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

            // 3. Real NPCs
            for npc in snap.npcs {
                drawCharacterSprite(
                    context: &world,
                    x: CGFloat(npc.x) - camX,
                    footY: CGFloat(npc.y) - camY + 2,
                    headIdx: npc.head,
                    bodyIdx: 1,
                    legIdx: 2,
                    dir: 1,
                    name: npc.name,
                    nameColor: Color(red: 1.0, green: 0.90, blue: 0.40),
                    bob: 0
                )
            }

            // 4. Real Animated Mobs / Vĩ Thú Bosses + Focus Arrow
            for (idx, mob) in snap.mobs.enumerated() {
                let mx = CGFloat(mob.x) - camX
                let my = CGFloat(mob.y) - camY + 2
                let isTarget = (idx == (snap.viewed_target_idx % max(1, snap.mobs.count)))
                drawMobSprite(context: &world, mob: mob, x: mx, footY: my, now: now, isTarget: isTarget)
            }

            // 5. Other synced squad accounts in same map & zone
            let walkBob = account.auto ? CGFloat(sin(now * 9.0) * 1.5) : 0
            let peers = snap.accounts.filter { $0.id != account.id && $0.map_id == account.map_id && $0.zone == account.zone }.prefix(6)
            for p in peers {
                drawCharacterSprite(
                    context: &world,
                    x: CGFloat(p.x) - camX,
                    footY: CGFloat(p.y) - camY + 2,
                    headIdx: p.head,
                    bodyIdx: p.body,
                    legIdx: p.leg,
                    dir: p.dir,
                    name: p.char,
                    nameColor: Color(red: 0.64, green: 0.95, blue: 0.35),
                    bob: p.auto ? walkBob : 0
                )
            }

            // 6. Active Viewed Ninja Character
            drawCharacterSprite(
                context: &world,
                x: CGFloat(account.x) - camX,
                footY: CGFloat(account.y) - camY + 2,
                headIdx: account.head,
                bodyIdx: account.body,
                legIdx: account.leg,
                dir: account.dir,
                name: account.char,
                nameColor: Color(red: 0.50, green: 0.98, blue: 1.0),
                bob: walkBob
            )

            // 7. Real NSO Skill Effects (Big3.png)
            for fx in snap.effects {
                let fIdx = abs(fx.kind) % fxRects.count
                let r = fxRects[fIdx]
                if let im = cache.crop("big3", rect: r, cacheKey: "fx_\(fIdx)") {
                    let sx = CGFloat(fx.x) - camX - r.width * 0.55
                    let sy = CGFloat(fx.y) - camY - r.height * 0.55
                    world.opacity = min(1.0, Double(fx.life) / 6.0)
                    world.draw(im, in: CGRect(x: sx, y: sy, width: r.width * 1.1, height: r.height * 1.1))
                    world.opacity = 1.0
                }
            }

            // 8. Floating Java-Style Damage & Heal Popups
            for d in snap.dmgs {
                let dx = CGFloat(d.x) - camX
                let dy = CGFloat(d.y) - camY
                let col: Color = d.heal ? Color(red: 0.3, green: 0.95, blue: 0.5) : Color(red: 1.0, green: 0.88, blue: 0.25)
                drawOutlinedText(context: &world, text: d.txt, at: CGPoint(x: dx, y: dy), color: col, size: 11)
            }
        }

        // 9. Real NSO Top HUD (Screen-space crisp scaling)
        if let topbar = cache.swiftImage("topbar") {
            context.draw(topbar, in: CGRect(x: 6, y: 6, width: 141, height: 45))
            let hSafe = abs(account.head) % 4
            let hr = headRects[hSafe]
            if let headIm = cache.crop("big0", rect: hr, cacheKey: "head_\(hSafe)") {
                context.draw(headIm, in: CGRect(x: 15, y: 14, width: 22, height: 20))
            }
            context.fill(Path(CGRect(x: 60, y: 14, width: 74.0 * CGFloat(max(0, min(100, account.hp))) / 100.0, height: 8)), with: .color(Color(red: 0.85, green: 0.15, blue: 0.15)))
            context.fill(Path(CGRect(x: 60, y: 28, width: 52.0 * CGFloat(max(0, min(100, account.mp))) / 100.0, height: 7)), with: .color(Color(red: 0.15, green: 0.46, blue: 0.98)))
            drawOutlinedText(context: &context, text: "Lv.\(account.lv)", at: CGPoint(x: 26, y: 48), color: Color.yellow, size: 10)
            drawOutlinedText(context: &context, text: "\(account.hp)%", at: CGPoint(x: 96, y: 18), color: Color.white, size: 9)
        }

        if let mapBorder = cache.swiftImage("mapborder"), let map = mapData {
            let mx = size.width - 67
            let my: CGFloat = 6
            context.fill(Path(CGRect(x: mx + 3, y: my + 3, width: 55, height: 37)), with: .color(Color.black.opacity(0.75)))
            context.fill(Path(CGRect(x: mx + 5, y: my + 27, width: 51, height: 8)), with: .color(Color(red: 0.30, green: 0.66, blue: 0.38)))
            let mapPxW = max(1, CGFloat(map.w * 24))
            let pDotX = mx + 6 + max(0, min(48, (CGFloat(account.x) / mapPxW) * 48))
            context.fill(Path(CGRect(x: pDotX, y: my + 24, width: 4, height: 4)), with: .color(.yellow))
            for mob in snap.mobs {
                let mDotX = mx + 6 + max(0, min(48, (CGFloat(mob.x) / mapPxW) * 48))
                context.fill(Path(CGRect(x: mDotX, y: my + 24, width: 3, height: 3)), with: .color(.red))
            }
            context.draw(mapBorder, in: CGRect(x: mx, y: my, width: 61, height: 43))
            drawOutlinedText(context: &context, text: "\(account.map_name) K\(account.zone)", at: CGPoint(x: size.width - 8, y: 58), color: Color.yellow, size: 10, anchor: .trailing)
            drawOutlinedText(context: &context, text: "\(account.yen) Yên", at: CGPoint(x: size.width - 8, y: 71), color: Color.white, size: 10, anchor: .trailing)
        }
    }

    private func drawFlipped(_ context: inout GraphicsContext, image: Image, rect: CGRect, flip: Bool) {
        if !flip {
            context.draw(image, in: rect)
        } else {
            context.drawLayer { layer in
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

    private func drawCharacterSprite(
        context: inout GraphicsContext,
        x: CGFloat,
        footY: CGFloat,
        headIdx: Int,
        bodyIdx: Int,
        legIdx: Int,
        dir: Int,
        name: String,
        nameColor: Color,
        bob: CGFloat
    ) {
        let cache = NsoAssetCache.shared
        let hI = abs(headIdx) % headRects.count
        let bI = abs(bodyIdx) % bodyRects.count
        let lI = abs(legIdx) % legRects.count
        let hR = headRects[hI]
        let bR = bodyRects[bI]
        let lR = legRects[lI]
        let flip = dir < 0

        // Shadow ellipse
        context.fill(
            Path(ellipseIn: CGRect(x: x - 11, y: footY - 4, width: 22, height: 6)),
            with: .color(Color.black.opacity(0.4))
        )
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

    private func drawMobSprite(
        context: inout GraphicsContext,
        mob: WorldMobModel,
        x: CGFloat,
        footY: CGFloat,
        now: TimeInterval,
        isTarget: Bool
    ) {
        let cache = NsoAssetCache.shared
        let bounce = CGFloat(sin(now * 4.5 + Double(mob.id)) * 1.8)
        let scale: CGFloat = mob.is_boss ? 1.0 : 0.72

        context.fill(
            Path(ellipseIn: CGRect(x: x - 20 * scale, y: footY - 5, width: 40 * scale, height: 8 * scale)),
            with: .color(Color.black.opacity(0.42))
        )

        if mob.boss_kind == 0 {
            let tIdx = Int(now * 6.0) % del9Tails.count
            let tR = del9Tails[tIdx]
            let bR = CGRect(x: 135, y: 81, width: 28, height: 20)
            let hR = mob.hit > 0 ? CGRect(x: 75, y: 54, width: 28, height: 29) : CGRect(x: 103, y: 54, width: 29, height: 28)
            if let tail = cache.crop("del9", rect: tR, cacheKey: "d9t_\(tIdx)") {
                context.draw(tail, in: CGRect(x: x + 2 * scale, y: footY - (tR.height + 6) * scale + bounce, width: tR.width * scale, height: tR.height * scale))
            }
            if let body = cache.crop("del9", rect: bR, cacheKey: "d9b") {
                context.draw(body, in: CGRect(x: x - 16 * scale, y: footY - bR.height * scale + bounce, width: bR.width * scale, height: bR.height * scale))
            }
            if let head = cache.crop("del9", rect: hR, cacheKey: mob.hit > 0 ? "d9hr" : "d9hi") {
                context.draw(head, in: CGRect(x: x - 34 * scale, y: footY - (bR.height + hR.height - 12) * scale + bounce, width: hR.width * scale, height: hR.height * scale))
            }
        } else {
            let tIdx = Int(now * 6.0) % del5Tails.count
            let tR = del5Tails[tIdx]
            let bR = CGRect(x: 99, y: 0, width: 42, height: 37)
            let hR = mob.hit > 0 ? CGRect(x: 112, y: 78, width: 29, height: 26) : CGRect(x: 85, y: 78, width: 28, height: 26)
            if let tail = cache.crop("del5", rect: tR, cacheKey: "d5t_\(tIdx)") {
                context.draw(tail, in: CGRect(x: x + 10 * scale, y: footY - (tR.height + 8) * scale + bounce, width: tR.width * scale, height: tR.height * scale))
            }
            if let body = cache.crop("del5", rect: bR, cacheKey: "d5b") {
                context.draw(body, in: CGRect(x: x - 20 * scale, y: footY - bR.height * scale + bounce, width: bR.width * scale, height: bR.height * scale))
            }
            if let head = cache.crop("del5", rect: hR, cacheKey: mob.hit > 0 ? "d5ho" : "d5hi") {
                context.draw(head, in: CGRect(x: x - 36 * scale, y: footY - (bR.height + 6) * scale + bounce, width: hR.width * scale, height: hR.height * scale))
            }
        }

        let topY = footY - 60 * scale
        drawOutlinedText(context: &context, text: "\(mob.name) Lv.\(mob.lv)", at: CGPoint(x: x - 4, y: topY - 8), color: mob.is_boss ? Color.orange : Color.white, size: 9)
        let hpRatio = max(0, min(1, CGFloat(mob.hp) / CGFloat(max(1, mob.max_hp))))
        context.fill(Path(CGRect(x: x - 26, y: topY - 2, width: 46, height: 5)), with: .color(.black))
        context.fill(Path(CGRect(x: x - 25, y: topY - 1, width: 44 * hpRatio, height: 3)), with: .color(.red))

        if isTarget, let focusIm = cache.swiftImage("focus") {
            let arrowBob = CGFloat(sin(now * 8.0) * 3.0)
            context.draw(focusIm, in: CGRect(x: x - 12, y: topY - 30 + arrowBob, width: 18, height: 18))
        }
    }
}
