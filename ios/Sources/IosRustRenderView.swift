import SwiftUI
import UIKit
import CoreGraphics

// MARK: - Ultra-Thin CoreGraphics Blitter for 100% Pure-Rust Official TeaMobi iOS Engine (`core/src/ios_renderer.rs`)
// Zero game logic in Swift: Rust computes 100% of TeaMobi iOS screens (`SelectServerScr`, `LoginScr`, `MsgDlg`,
// `SelectCharScr`, `GameScr`, `Menu`, 6x5 Bag, NPC Dialog, exact `Paint.paintFrame` 9-slice `hd/bd0..4` + `hd/bd2`,
// `Paint.paintInputTf` `hd/tf`, `Paint.paintCheckPass` `hd/check`, `GameCanvas.paintBGGameScr` native 4x parallax +
// `bg/sun0` + `bg/cl0`, `TileMap` 24x24 tiles + `t/mini_1..4` minimap, `GameScr.paintInfoBar` + `paintTouchControl`).
// When `isPaused0Fps == true`, CADisplayLink pauses completely -> TRUE 0.0 FPS GPU while Rust sessions keep running!

private final class RustCgCache {
    static let shared = RustCgCache()
    private var imgCache: [String: CGImage] = [:]
    private var missingImg: Set<String> = []
    private var regionCache: [String: CGImage] = [:]
    private var tileSheetCache: [String: CGImage] = [:]
    private var tileSliceCache: [String: CGImage] = [:]
    private var miniSheetCache: [UInt8: CGImage] = [:]
    private var miniSliceCache: [String: CGImage] = [:]
    private var smallCropCache: [String: CGImage] = [:]
    private var dynImgCache: [Int: CGImage] = [:]
    private var dynMissAt: [Int: TimeInterval] = [:]
    private var mobCache: [String: CGImage] = [:]
    private var mobMissAt: [String: TimeInterval] = [:]
    private var fontCache: [Int: UIFont] = [:]

    func bundledImage(_ relPath: String) -> CGImage? {
        if let c = imgCache[relPath] { return c }
        if missingImg.contains(relPath) { return nil }
        let parts = relPath.split(separator: "/", maxSplits: 1).map(String.init)
        let sub = parts.count == 2 ? "nso_assets/\(parts[0])" : "nso_assets"
        let name = parts.count == 2 ? parts[1] : relPath
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: sub),
              let ui = UIImage(contentsOfFile: url.path),
              let cg = ui.cgImage else {
            missingImg.insert(relPath)
            return nil
        }
        imgCache[relPath] = cg
        return cg
    }

    /// Crops a logical `(sx, sy, sw, sh)` region from a bundled 4x Retina HD PNG sheet (e.g. `hd/tf`, `hd/check`, `u/f`, `hd/bd0..4`).
    func bundledRegion(_ relPath: String, sx: Int, sy: Int, sw: Int, sh: Int, scale: Int) -> CGImage? {
        guard sw > 0, sh > 0 else { return nil }
        let s = max(1, scale)
        let key = "\(relPath)_\(sx)_\(sy)_\(sw)_\(sh)_\(s)"
        if let c = regionCache[key] { return c }
        guard let cg = bundledImage(relPath) else { return nil }
        let px = sx * s
        let py = sy * s
        let pw = sw * s
        let ph = sh * s
        let rect = CGRect(x: px, y: py, width: pw, height: ph)
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard rect.width >= 1, rect.height >= 1, let sub = cg.cropping(to: rect) else { return nil }
        if regionCache.count > 400 { regionCache.removeAll() }
        regionCache[key] = sub
        return sub
    }

    private func loadTileSheet(_ rel: String) -> CGImage? {
        if let c = tileSheetCache[rel] { return c }
        guard let url = Bundle.main.url(forResource: rel, withExtension: "png", subdirectory: "nso_assets/t"),
              let ui = UIImage(contentsOfFile: url.path),
              let cg = ui.cgImage else { return nil }
        tileSheetCache[rel] = cg
        return cg
    }

    func tileSlice(tileSet: UInt8, idx1Based: UInt8) -> CGImage? {
        guard idx1Based > 0 else { return nil }
        let key = "\(tileSet)_\(idx1Based)"
        if let c = tileSliceCache[key] { return c }
        let z = Int(idx1Based) - 1
        if let cgA = loadTileSheet("\(tileSet)a"), cgA.width > 0 {
            let step = cgA.width
            let countA = cgA.height / step
            if z < countA {
                if let sub = cgA.cropping(to: CGRect(x: 0, y: z * step, width: step, height: step)) {
                    if tileSliceCache.count > 700 { tileSliceCache.removeAll() }
                    tileSliceCache[key] = sub
                    return sub
                }
            } else if let cgB = loadTileSheet("\(tileSet)b"), cgB.width > 0 {
                let stepB = cgB.width
                let y = (z - countA) * stepB
                if y >= 0 && y + stepB <= cgB.height,
                   let sub = cgB.cropping(to: CGRect(x: 0, y: y, width: stepB, height: stepB)) {
                    if tileSliceCache.count > 700 { tileSliceCache.removeAll() }
                    tileSliceCache[key] = sub
                    return sub
                }
            }
        }
        return nil
    }

    /// Slices official TeaMobi minimap tiles from `nso_assets/t/mini_{tileSet}.png` (`8x8` or `24x24` strips).
    func miniTileSlice(tileSet: UInt8, idx1Based: UInt8) -> CGImage? {
        guard idx1Based > 0 else { return nil }
        let ts = max(1, min(4, tileSet))
        let key = "\(ts)_\(idx1Based)"
        if let c = miniSliceCache[key] { return c }
        let sheet: CGImage?
        if let cached = miniSheetCache[ts] {
            sheet = cached
        } else if let url = Bundle.main.url(forResource: "mini_\(ts)", withExtension: "png", subdirectory: "nso_assets/t"),
                  let ui = UIImage(contentsOfFile: url.path),
                  let cg = ui.cgImage {
            miniSheetCache[ts] = cg
            sheet = cg
        } else {
            sheet = nil
        }
        guard let cg = sheet, cg.width > 0 else { return nil }
        let step = cg.width
        let y = (Int(idx1Based) - 1) * step
        guard y >= 0, y + step <= cg.height,
              let sub = cg.cropping(to: CGRect(x: 0, y: y, width: step, height: step)) else { return nil }
        if miniSliceCache.count > 500 { miniSliceCache.removeAll() }
        miniSliceCache[key] = sub
        return sub
    }

    func smallSprite(imgId: Int, bigIdx: Int8, sx: Int, sy: Int, sw: Int, sh: Int, cacheRoot: String) -> (CGImage, CGFloat, CGFloat)? {
        if bigIdx >= 0 && bigIdx <= 4 && sw > 0 && sh > 0 {
            let key = "\(bigIdx)_\(sx)_\(sy)_\(sw)_\(sh)"
            if let c = smallCropCache[key] {
                return (c, CGFloat(sw), CGFloat(sh))
            }
            guard let atlas = bundledImage("img/Big\(bigIdx)") else { return nil }
            let scale = max(1, atlas.width / 255)
            let rect = CGRect(x: sx * scale, y: sy * scale, width: sw * scale, height: sh * scale)
                .intersection(CGRect(x: 0, y: 0, width: atlas.width, height: atlas.height))
            guard rect.width >= 1, rect.height >= 1, let sub = atlas.cropping(to: rect) else { return nil }
            if smallCropCache.count > 900 { smallCropCache.removeAll() }
            smallCropCache[key] = sub
            return (sub, CGFloat(sw), CGFloat(sh))
        }
        guard imgId >= 0, !cacheRoot.isEmpty else { return nil }
        if let c = dynImgCache[imgId] {
            return (c, CGFloat(c.width), CGFloat(c.height))
        }
        let now = Date().timeIntervalSince1970
        if let miss = dynMissAt[imgId], (now - miss) < 1.2 { return nil }
        let path = "\(cacheRoot)/img/\(imgId).png"
        if let ui = UIImage(contentsOfFile: path), let cg = ui.cgImage {
            dynImgCache[imgId] = cg
            return (cg, CGFloat(cg.width), CGFloat(cg.height))
        }
        dynMissAt[imgId] = now
        return nil
    }

    func mobSprite(tid: Int, frameIdx: UInt8, cacheRoot: String) -> CGImage? {
        guard tid >= 0, !cacheRoot.isEmpty else { return nil }
        let key = "\(tid)_\(frameIdx)"
        if let c = mobCache[key] { return c }
        let now = Date().timeIntervalSince1970
        if let miss = mobMissAt[key], (now - miss) < 1.5 { return mobCache["\(tid)_0"] }
        let p = "\(cacheRoot)/mob/\(tid)_\(frameIdx).png"
        if let ui = UIImage(contentsOfFile: p), let cg = ui.cgImage {
            mobCache[key] = cg
            return cg
        }
        if frameIdx != 0 {
            let p0 = "\(cacheRoot)/mob/\(tid)_0.png"
            if let ui = UIImage(contentsOfFile: p0), let cg = ui.cgImage {
                mobCache["\(tid)_0"] = cg
                mobCache[key] = cg
                return cg
            }
        }
        mobMissAt[key] = now
        return nil
    }

    func font(size: Int, bold: Bool = true) -> UIFont {
        let s = max(7, min(22, size))
        let k = bold ? s : (s + 100)
        if let f = fontCache[k] { return f }
        let f = bold ? UIFont.boldSystemFont(ofSize: CGFloat(s)) : UIFont.systemFont(ofSize: CGFloat(s), weight: .semibold)
        fontCache[k] = f
        return f
    }
}

final class IosRustCanvasUIView: UIView {
    private var displayLink: CADisplayLink?
    var cacheRoot: String = ""
    var isPaused0Fps: Bool = false {
        didSet {
            displayLink?.isPaused = isPaused0Fps
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        isMultipleTouchEnabled = false
        contentScaleFactor = UIScreen.main.scale
        let dl = CADisplayLink(target: self, selector: #selector(onTick))
        dl.preferredFramesPerSecond = 30
        dl.add(to: .main, forMode: .common)
        self.displayLink = dl
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func onTick() {
        if !isPaused0Fps {
            setNeedsDisplay()
        }
    }

    private func readU8(_ p: UnsafeRawBufferPointer, _ off: inout Int) -> UInt8? {
        guard off + 1 <= p.count else { return nil }
        let v = p[off]
        off += 1
        return v
    }

    private func readI16(_ p: UnsafeRawBufferPointer, _ off: inout Int) -> Int16? {
        guard off + 2 <= p.count else { return nil }
        let lo = UInt16(p[off])
        let hi = UInt16(p[off + 1])
        off += 2
        return Int16(bitPattern: lo | (hi << 8))
    }

    private func readU16(_ p: UnsafeRawBufferPointer, _ off: inout Int) -> UInt16? {
        guard off + 2 <= p.count else { return nil }
        let lo = UInt16(p[off])
        let hi = UInt16(p[off + 1])
        off += 2
        return lo | (hi << 8)
    }

    private func readU32(_ p: UnsafeRawBufferPointer, _ off: inout Int) -> UInt32? {
        guard off + 4 <= p.count else { return nil }
        let v = UInt32(p[off]) | (UInt32(p[off + 1]) << 8) | (UInt32(p[off + 2]) << 16) | (UInt32(p[off + 3]) << 24)
        off += 4
        return v
    }

    /// Draws a CGImage in UIKit top-down logical coordinates with TeaMobi Sprite transforms:
    /// `transform`: 0 = NONE, 1 = FLIP_Y (TRANS_MIRROR_ROT180), 2 = FLIP_X (TRANS_MIRROR), 3 = ROT180 (FLIP_X + FLIP_Y).
    private func drawCgTransformed(_ ctx: CGContext, _ cg: CGImage, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, transform: UInt8) {
        ctx.saveGState()
        switch transform & 3 {
        case 1: // FLIP_Y (vertical mirror)
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: 1, y: 1)
        case 2: // FLIP_X (horizontal mirror)
            ctx.translateBy(x: x + w, y: y + h)
            ctx.scaleBy(x: -1, y: -1)
        case 3: // ROT180 (flip X + flip Y)
            ctx.translateBy(x: x + w, y: y)
            ctx.scaleBy(x: -1, y: 1)
        default: // 0 = Upright
            ctx.translateBy(x: x, y: y + h)
            ctx.scaleBy(x: 1, y: -1)
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    override func draw(_ rect: CGRect) {
        guard !isPaused0Fps, bounds.width > 1, bounds.height > 1 else { return }
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        var byteLen: UInt32 = 0
        guard let rawPtr = nso_ios_render_frame(420, 262, &byteLen), byteLen >= 12 else { return }
        defer { nso_ios_free_buf(rawPtr, byteLen) }

        let buf = UnsafeRawBufferPointer(start: rawPtr, count: Int(byteLen))
        guard buf[0] == 0x4E, buf[1] == 0x53, buf[2] == 0x4F, buf[3] == 0x52 else { return }
        var off = 4
        guard let cw = readU16(buf, &off), let ch = readU16(buf, &off), let cmdCount = readU32(buf, &off) else { return }

        ctx.saveGState()
        ctx.interpolationQuality = .medium
        ctx.scaleBy(x: bounds.width / CGFloat(max(1, cw)), y: bounds.height / CGFloat(max(1, ch)))

        let cache = RustCgCache.shared
        var clipActive = false

        for _ in 0..<cmdCount {
            guard let op = readU8(buf, &off) else { break }
            switch op {
            case 1: // OP_FILL_RECT
                guard let x = readI16(buf, &off), let y = readI16(buf, &off),
                      let w = readI16(buf, &off), let h = readI16(buf, &off),
                      let r = readU8(buf, &off), let g = readU8(buf, &off),
                      let b = readU8(buf, &off), let a = readU8(buf, &off) else { break }
                ctx.setFillColor(red: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: CGFloat(a)/255)
                ctx.fill(CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h)))

            case 2: // OP_STROKE_RECT
                guard let x = readI16(buf, &off), let y = readI16(buf, &off),
                      let w = readI16(buf, &off), let h = readI16(buf, &off),
                      let r = readU8(buf, &off), let g = readU8(buf, &off),
                      let b = readU8(buf, &off), let a = readU8(buf, &off),
                      let lw = readU8(buf, &off) else { break }
                ctx.setStrokeColor(red: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: CGFloat(a)/255)
                ctx.setLineWidth(CGFloat(max(1, lw)))
                ctx.stroke(CGRect(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5, width: CGFloat(w), height: CGFloat(h)))

            case 3: // OP_DRAW_IMG (flags: bits 0..1 = TeaMobi transform 0..3; if dw<=0 or dh<=0 uses native cg/4 logical size!)
                guard let dx = readI16(buf, &off), let dy = readI16(buf, &off),
                      let dw = readI16(buf, &off), let dh = readI16(buf, &off),
                      let transform = readU8(buf, &off), let plen = readU8(buf, &off),
                      off + Int(plen) <= buf.count else { break }
                let pathBytes = Data(bytes: rawPtr.advanced(by: off), count: Int(plen))
                off += Int(plen)
                if let path = String(data: pathBytes, encoding: .utf8),
                   let cg = cache.bundledImage(path) {
                    let w = dw > 0 ? CGFloat(dw) : max(1, CGFloat(cg.width) / 4.0)
                    let h = dh > 0 ? CGFloat(dh) : max(1, CGFloat(cg.height) / 4.0)
                    drawCgTransformed(ctx, cg, x: CGFloat(dx), y: CGFloat(dy), w: w, h: h, transform: transform)
                }

            case 4: // OP_DRAW_TILE
                guard let ts = readU8(buf, &off), let tidx = readU8(buf, &off),
                      let dx = readI16(buf, &off), let dy = readI16(buf, &off),
                      let sz = readI16(buf, &off) else { break }
                if let cg = cache.tileSlice(tileSet: ts, idx1Based: tidx) {
                    drawCgTransformed(ctx, cg, x: CGFloat(dx), y: CGFloat(dy), w: CGFloat(sz), h: CGFloat(sz), transform: 0)
                }

            case 5: // OP_DRAW_SMALL
                guard let imgId = readI16(buf, &off), let bigRaw = readU8(buf, &off),
                      let sx = readI16(buf, &off), let sy = readI16(buf, &off),
                      let sw = readI16(buf, &off), let sh = readI16(buf, &off),
                      let dx = readI16(buf, &off), let dy = readI16(buf, &off),
                      let flip = readU8(buf, &off) else { break }
                let bigIdx = Int8(bitPattern: bigRaw)
                if let (cg, w, h) = cache.smallSprite(imgId: Int(imgId), bigIdx: bigIdx, sx: Int(sx), sy: Int(sy), sw: Int(sw), sh: Int(sh), cacheRoot: cacheRoot) {
                    drawCgTransformed(ctx, cg, x: CGFloat(dx), y: CGFloat(dy), w: w, h: h, transform: flip != 0 ? 2 : 0)
                }

            case 6: // OP_DRAW_MOB
                guard let tid = readI16(buf, &off), let dx = readI16(buf, &off),
                      let dy = readI16(buf, &off), let flip = readU8(buf, &off),
                      let hitFlash = readU8(buf, &off), let frameIdx = readU8(buf, &off) else { break }
                if let cg = cache.mobSprite(tid: Int(tid), frameIdx: frameIdx, cacheRoot: cacheRoot) {
                    let mw = CGFloat(min(54, max(20, cg.width)))
                    let mh = CGFloat(min(54, max(20, cg.height)))
                    drawCgTransformed(ctx, cg, x: CGFloat(dx) - mw/2, y: CGFloat(dy) - mh, w: mw, h: mh, transform: flip != 0 ? 2 : 0)
                } else {
                    let r: CGFloat = hitFlash != 0 ? 1.0 : 0.72
                    let g: CGFloat = hitFlash != 0 ? 0.35 : 0.24
                    let b: CGFloat = hitFlash != 0 ? 0.30 : 0.32
                    ctx.setFillColor(red: r, green: g, blue: b, alpha: 0.95)
                    ctx.fillEllipse(in: CGRect(x: CGFloat(dx) - 11, y: CGFloat(dy) - 24, width: 22, height: 22))
                    ctx.setFillColor(red: 1, green: 0.9, blue: 0.2, alpha: 1)
                    ctx.fill(CGRect(x: CGFloat(dx) - 5, y: CGFloat(dy) - 16, width: 3, height: 3))
                    ctx.fill(CGRect(x: CGFloat(dx) + 2, y: CGFloat(dy) - 16, width: 3, height: 3))
                }

            case 7: // OP_DRAW_TEXT
                guard let x = readI16(buf, &off), let y = readI16(buf, &off),
                      let sz = readU8(buf, &off), let align = readU8(buf, &off),
                      let r = readU8(buf, &off), let g = readU8(buf, &off),
                      let b = readU8(buf, &off), let shadow = readU8(buf, &off),
                      let tlen = readU16(buf, &off), off + Int(tlen) <= buf.count else { break }
                let textData = Data(bytes: rawPtr.advanced(by: off), count: Int(tlen))
                off += Int(tlen)
                if let str = String(data: textData, encoding: .utf8) {
                    let ns = str as NSString
                    let font = cache.font(size: Int(sz))
                    let fg = UIColor(red: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: 1.0)
                    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
                    let size = ns.size(withAttributes: attrs)
                    var drawX = CGFloat(x)
                    if align == 1 { drawX -= size.width / 2 }
                    else if align == 2 { drawX -= size.width }
                    if shadow != 0 {
                        let shAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black.withAlphaComponent(0.9)]
                        ns.draw(at: CGPoint(x: drawX + 0.8, y: CGFloat(y) + 0.8), withAttributes: shAttrs)
                    }
                    ns.draw(at: CGPoint(x: drawX, y: CGFloat(y)), withAttributes: attrs)
                }

            case 8: // OP_DRAW_CIRCLE
                guard let cx = readI16(buf, &off), let cy = readI16(buf, &off),
                      let rad = readI16(buf, &off),
                      let fr = readU8(buf, &off), let fg = readU8(buf, &off),
                      let fb = readU8(buf, &off), let fa = readU8(buf, &off),
                      let sr = readU8(buf, &off), let sg = readU8(buf, &off),
                      let sb = readU8(buf, &off), let sa = readU8(buf, &off) else { break }
                let rr = CGRect(x: CGFloat(cx - rad), y: CGFloat(cy - rad), width: CGFloat(rad * 2), height: CGFloat(rad * 2))
                if fa > 0 {
                    ctx.setFillColor(red: CGFloat(fr)/255, green: CGFloat(fg)/255, blue: CGFloat(fb)/255, alpha: CGFloat(fa)/255)
                    ctx.fillEllipse(in: rr)
                }
                if sa > 0 {
                    ctx.setStrokeColor(red: CGFloat(sr)/255, green: CGFloat(sg)/255, blue: CGFloat(sb)/255, alpha: CGFloat(sa)/255)
                    ctx.setLineWidth(1.2)
                    ctx.strokeEllipse(in: rr)
                }

            case 9: // OP_SET_CLIP
                guard let x = readI16(buf, &off), let y = readI16(buf, &off),
                      let w = readI16(buf, &off), let h = readI16(buf, &off) else { break }
                if clipActive {
                    ctx.restoreGState()
                    clipActive = false
                }
                if w > 0 && h > 0 {
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h)))
                    clipActive = true
                }

            case 10: // OP_DRAW_IMG_REGION (exact TeaMobi `drawRegion`: hd/tf 3-slice, hd/check, u/f shuriken, hd/bd0..4 flips!)
                guard let dx = readI16(buf, &off), let dy = readI16(buf, &off),
                      let dw = readI16(buf, &off), let dh = readI16(buf, &off),
                      let sx = readI16(buf, &off), let sy = readI16(buf, &off),
                      let sw = readI16(buf, &off), let sh = readI16(buf, &off),
                      let scale = readU8(buf, &off), let transform = readU8(buf, &off),
                      let plen = readU8(buf, &off), off + Int(plen) <= buf.count else { break }
                let pathBytes = Data(bytes: rawPtr.advanced(by: off), count: Int(plen))
                off += Int(plen)
                if let path = String(data: pathBytes, encoding: .utf8),
                   let sub = cache.bundledRegion(path, sx: Int(sx), sy: Int(sy), sw: Int(sw), sh: Int(sh), scale: Int(scale)) {
                    drawCgTransformed(ctx, sub, x: CGFloat(dx), y: CGFloat(dy), w: CGFloat(dw), h: CGFloat(dh), transform: transform)
                }

            case 11: // OP_DRAW_BG_TILED (exact native 4x-divided horizontal parallax tiling, ZERO distortion!)
                guard let baseY = readI16(buf, &off), let offsetX = readI16(buf, &off),
                      let screenW = readI16(buf, &off), let alignBottom = readU8(buf, &off),
                      let plen = readU8(buf, &off), off + Int(plen) <= buf.count else { break }
                let pathBytes = Data(bytes: rawPtr.advanced(by: off), count: Int(plen))
                off += Int(plen)
                if let path = String(data: pathBytes, encoding: .utf8),
                   let cg = cache.bundledImage(path), cg.width > 1, cg.height > 1 {
                    let lw = max(1.0, CGFloat(cg.width) / 4.0)
                    let lh = max(1.0, CGFloat(cg.height) / 4.0)
                    let drawY = alignBottom != 0 ? (CGFloat(baseY) - lh) : CGFloat(baseY)
                    let lwInt = max(1, Int(lw.rounded()))
                    let modX = CGFloat(((Int(offsetX) % lwInt) + lwInt) % lwInt)
                    var x = -modX
                    while x < CGFloat(screenW) {
                        drawCgTransformed(ctx, cg, x: x, y: drawY, w: lw, h: lh, transform: 0)
                        x += lw
                    }
                }

            case 12: // OP_DRAW_MINITILE (official TeaMobi `t/mini_{1..4}.png` minimap tiles!)
                guard let ts = readU8(buf, &off), let tidx = readU8(buf, &off),
                      let dx = readI16(buf, &off), let dy = readI16(buf, &off),
                      let sz = readI16(buf, &off) else { break }
                if let cg = cache.miniTileSlice(tileSet: ts, idx1Based: tidx) {
                    drawCgTransformed(ctx, cg, x: CGFloat(dx), y: CGFloat(dy), w: CGFloat(sz), h: CGFloat(sz), transform: 0)
                }

            default:
                break
            }
        }

        if clipActive { ctx.restoreGState() }
        ctx.restoreGState()
    }

    private func sendTouch(_ kind: UInt8, _ touches: Set<UITouch>) {
        guard let t = touches.first, bounds.width > 1, bounds.height > 1 else { return }
        let pt = t.location(in: self)
        let lx = Int16(max(0, min(420, Int((pt.x * 420.0 / bounds.width).rounded()))))
        let ly = Int16(max(0, min(262, Int((pt.y * 262.0 / bounds.height).rounded()))))
        nso_ios_touch(kind, lx, ly)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { sendTouch(0, touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { sendTouch(1, touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { sendTouch(2, touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { sendTouch(2, touches) }
}

struct IosRustRenderRepresentable: UIViewRepresentable {
    var isPaused0Fps: Bool
    var cacheRoot: String

    func makeUIView(context: Context) -> IosRustCanvasUIView {
        let v = IosRustCanvasUIView(frame: .zero)
        v.cacheRoot = cacheRoot
        v.isPaused0Fps = isPaused0Fps
        return v
    }

    func updateUIView(_ uiView: IosRustCanvasUIView, context: Context) {
        uiView.cacheRoot = cacheRoot
        if uiView.isPaused0Fps != isPaused0Fps {
            uiView.isPaused0Fps = isPaused0Fps
        }
    }
}
