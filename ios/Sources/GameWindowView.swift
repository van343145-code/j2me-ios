import SwiftUI
import UIKit

final class NsoAssetCache {
    static let shared = NsoAssetCache()
    private var images: [String: UIImage] = [:]
    private var maps: [Int: (w: Int, h: Int, tiles: [UInt8])] = [:]

    func image(_ name: String) -> UIImage? {
        if let cached = images[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "nso_assets"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        images[name] = img
        return img
    }

    func map(_ mapId: Int) -> (w: Int, h: Int, tiles: [UInt8])? {
        if let cached = maps[mapId] { return cached }
        guard let url = Bundle.main.url(forResource: "map_\(mapId)", withExtension: "bin", subdirectory: "nso_assets"),
              let data = try? Data(contentsOf: url), data.count > 2 else { return nil }
        let w = Int(data[0])
        let h = Int(data[1])
        let tiles = Array(data.dropFirst(2))
        let entry = (w: w, h: h, tiles: tiles)
        maps[mapId] = entry
        return entry
    }

    func crop(_ sheetName: String, rect: CGRect) -> UIImage? {
        guard let cg = image(sheetName)?.cgImage,
              let sub = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: sub)
    }
}

struct GameWindowView: View {
    @ObservedObject var bridge: CoreBridge
    @Binding var isFullscreen: Bool

    private let headRects: [CGRect] = [
        CGRect(x: 27, y: 36, width: 24, height: 22),
        CGRect(x: 27, y: 0,  width: 24, height: 19),
        CGRect(x: 27, y: 81, width: 24, height: 22),
        CGRect(x: 29, y: 124, width: 23, height: 16)
    ]
    private let bodyRects: [CGRect] = [
        CGRect(x: 167, y: 3, width: 18, height: 16),
        CGRect(x: 167, y: 30, width: 17, height: 12)
    ]
    private let legRects: [CGRect] = [
        CGRect(x: 161, y: 19, width: 24, height: 11),
        CGRect(x: 167, y: 42, width: 20, height: 10),
        CGRect(x: 143, y: 17, width: 18, height: 13)
    ]

    var body: some View {
        let snap = bridge.snapshot
        let current = snap?.accounts.first(where: { $0.id == snap?.viewed_id })

        VStack(spacing: 0) {
            // Window Header
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.blue)
                    .frame(width: 8, height: 8)
                if let a = current {
                    Text("#\(a.id) \(a.char) · \(a.map_name) K\(a.zone)")
                        .font(.caption.bold())
                        .lineLimit(1)
                }
                Spacer()
                Button(bridge.darkMapMode ? "Sáng" : "Tối") {
                    bridge.darkMapMode.toggle()
                }
                .font(.caption)
                .buttonStyle(.bordered)

                Button(isFullscreen ? "Thu nhỏ" : "Phóng to") {
                    isFullscreen.toggle()
                }
                .font(.caption)
                .buttonStyle(.bordered)

                Button("Đóng (Ẩn)") {
                    isFullscreen = false
                    bridge.setViewed(0)
                }
                .font(.caption.bold())
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(UIColor.secondarySystemBackground))

            // Real-Asset NSO Canvas (stops completely when window is closed!)
            TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { _ in
                Canvas { context, size in
                    guard let a = current else { return }
                    renderGameScene(context: &context, size: size, account: a, allAccounts: snap?.accounts ?? [])
                }
                .frame(height: isFullscreen ? 360 : 210)
                .background(Color.black)
            }

            // Touch Controls
            HStack(spacing: 8) {
                Button("◀") { bridge.control("left") }.buttonStyle(.bordered)
                Button("▲") { bridge.control("jump") }.buttonStyle(.bordered)
                Button("▶") { bridge.control("right") }.buttonStyle(.bordered)
                Button("Đánh") { bridge.control("skill", arg: 0) }.buttonStyle(.borderedProminent)
                Button("Khu") { bridge.control("zone") }.buttonStyle(.bordered)
                Spacer()
                if let a = current {
                    Text("(\(a.x),\(a.y)) H<\(a.hp_min)%")
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(UIColor.secondarySystemBackground))
        }
        .overlay(
            Rectangle().frame(height: 2).foregroundColor(.blue),
            alignment: .bottom
        )
    }

    private func renderGameScene(context: inout GraphicsContext, size: CGSize, account: AccountModel, allAccounts: [AccountModel]) {
        let cache = NsoAssetCache.shared
        let mapData = cache.map(account.map_id) ?? cache.map(10)
        let tileSheetName = (account.map_id == 22 || account.map_id == 27) ? "t2" : "t1"
        let w = size.width
        let h = size.height

        if bridge.darkMapMode {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.04, green: 0.06, blue: 0.09)))
        } else {
            let sky = Gradient(colors: [Color(red: 0.24, green: 0.58, blue: 0.90), Color(red: 0.62, green: 0.85, blue: 1.0)])
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
            )
        }

        guard let map = mapData else { return }
        let mapPxW = CGFloat(map.w * 24)
        let mapPxH = CGFloat(map.h * 24)
        let camX = max(0, min(mapPxW - w, CGFloat(account.x) - w * 0.48))
        let camY = max(0, min(max(0, mapPxH - h), CGFloat(account.y) - h * 0.74))

        // Draw real 24x24 NSO tiles
        if let tileSheetCG = cache.image(tileSheetName)?.cgImage {
            let c0 = max(0, Int(floor(camX / 24)))
            let c1 = min(map.w - 1, Int(ceil((camX + w) / 24)))
            let r0 = max(0, Int(floor(camY / 24)))
            let r1 = min(map.h - 1, Int(ceil((camY + h) / 24)))

            if r0 <= r1 && c0 <= c1 {
                for r in r0...r1 {
                    for c in c0...c1 {
                        let v = Int(map.tiles[r * map.w + c])
                        if v > 0 {
                            let srcRect = CGRect(x: 0, y: (v - 1) * 24, width: 24, height: 24)
                            if let tileCG = tileSheetCG.cropping(to: srcRect) {
                                let img = Image(decorative: tileCG, scale: 1.0)
                                let dst = CGRect(x: CGFloat(c * 24) - camX, y: CGFloat(r * 24) - camY, width: 24, height: 24)
                                context.draw(img, in: dst)
                            }
                        }
                    }
                }
            }
        }

        // Draw teammates in same map/zone + viewed character
        let peers = allAccounts.filter { $0.id != account.id && $0.map_id == account.map_id && $0.zone == account.zone }.prefix(5)
        for p in peers {
            drawNinja(context: &context, acc: p, camX: camX, camY: camY, nameColor: .green)
        }
        drawNinja(context: &context, acc: account, camX: camX, camY: camY, nameColor: .cyan)

        // Draw real NSO Topbar HUD
        if let topbarUI = cache.image("topbar") {
            context.draw(Image(uiImage: topbarUI), in: CGRect(x: 4, y: 4, width: 141, height: 45))
            context.fill(Path(CGRect(x: 58, y: 12, width: 74.0 * CGFloat(account.hp) / 100.0, height: 8)), with: .color(.red))
            context.fill(Path(CGRect(x: 58, y: 26, width: 52.0 * CGFloat(account.mp) / 100.0, height: 7)), with: .color(.blue))
        }
        if let mapBorderUI = cache.image("mapborder") {
            let mx = w - 66
            context.fill(Path(CGRect(x: mx + 3, y: 7, width: 55, height: 37)), with: .color(Color.black.opacity(0.75)))
            let dotX = mx + 6 + (CGFloat(account.x) / max(1, mapPxW)) * 48
            context.fill(Path(CGRect(x: dotX, y: 28, width: 4, height: 4)), with: .color(.yellow))
            context.draw(Image(uiImage: mapBorderUI), in: CGRect(x: mx, y: 4, width: 61, height: 43))
        }
    }

    private func drawNinja(context: inout GraphicsContext, acc: AccountModel, camX: CGFloat, camY: CGFloat, nameColor: Color) {
        let cache = NsoAssetCache.shared
        let sx = CGFloat(acc.x) - camX
        let sy = CGFloat(acc.y) - camY + 2
        let hR = headRects[acc.head % headRects.count]
        let bR = bodyRects[acc.body % bodyRects.count]
        let lR = legRects[acc.leg % legRects.count]

        if let legImg = cache.crop("big3", rect: lR) {
            context.draw(Image(uiImage: legImg), in: CGRect(x: sx - lR.width / 2, y: sy - lR.height, width: lR.width, height: lR.height))
        }
        if let bodyImg = cache.crop("big3", rect: bR) {
            context.draw(Image(uiImage: bodyImg), in: CGRect(x: sx - bR.width / 2, y: sy - lR.height - bR.height + 4, width: bR.width, height: bR.height))
        }
        if let headImg = cache.crop("big0", rect: hR) {
            context.draw(Image(uiImage: headImg), in: CGRect(x: sx - hR.width / 2, y: sy - lR.height - bR.height - hR.height + 7, width: hR.width, height: hR.height))
        }
        context.draw(
            Text(acc.char).font(.system(size: 11, weight: .bold)).foregroundColor(nameColor),
            at: CGPoint(x: sx, y: sy - 46)
        )
    }
}
