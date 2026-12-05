import SwiftUI
import UIKit

// MARK: - 1. Exact Port of NSOVTIDOL's `Class_gx.java` Bitmap Pixel Font Engine (`x1/font/*.png` + `font_data/*`)

final class NsoBitmapFont {
    struct Glyph {
        let x: Int
        let y: Int
        let w: Int
        let h: Int
    }

    static let fullAlphabet: [Character] = Array(" 0123456789+-*='_?.,<>/[]{}!@#$%^&*():aáàảãạâấầẩẫậăắằẳẵặbcdđeéèẻẽẹêếềểễệfghiíìỉĩịjklmnoóòỏõọôốồổỗộơớờởỡợpqrstuúùủũụưứừửữựvxyýỳỷỹỵzwAÁÀẢÃẠĂẰẮẲẴẶÂẤẦẨẪẬBCDĐEÉÈẺẼẸÊẾỀỂỄỆFGHIÍÌỈĨỊJKLMNOÓÒỎÕỌÔỐỒỔỖỘƠỚỜỞỠỢPQRSTUÚÙỦŨỤƯỨỪỬỮỰVXYÝỲỶỸỴZW")
    static let numAlphabet: [Character] = Array(" 0123456789+-")

    // Exact Class_gx static font instances
    static let tahoma7bWhite  = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7b_white",  metrics: "tahoma_7b", spacing: 0)
    static let tahoma7bYellow = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7b_yellow", metrics: "tahoma_7b", spacing: 0)
    static let tahoma7bGreen  = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7b_green",  metrics: "tahoma_7b", spacing: 0)
    static let tahoma7bRed    = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7b_red",    metrics: "tahoma_7b", spacing: 0)
    static let tahoma7bBlue   = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7b_blue",   metrics: "tahoma_7b", spacing: 0)
    static let tahoma7Black   = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7",         metrics: "tahoma_7",  spacing: 0)
    static let tahoma7White   = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7_white",   metrics: "tahoma_7",  spacing: 0)
    static let tahoma7Yellow  = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7_yellow",  metrics: "tahoma_7",  spacing: 0)
    static let tahoma7Green   = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7_green",   metrics: "tahoma_7",  spacing: 0)
    static let tahoma7Red     = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7_red",     metrics: "tahoma_7",  spacing: 0)
    static let tahoma7Blue    = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7_blue",    metrics: "tahoma_7",  spacing: 0)
    static let tahoma7Grey    = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_7_grey",    metrics: "tahoma_7",  spacing: 0)
    static let tahoma8b       = NsoBitmapFont(chars: fullAlphabet, png: "tahoma_8b",        metrics: "tahoma_8b", spacing: -1)
    static let numberWhite    = NsoBitmapFont(chars: numAlphabet,  png: "number_white",     metrics: "number",    spacing: 0)
    static let numberYellow   = NsoBitmapFont(chars: numAlphabet,  png: "number_yellow",    metrics: "number",    spacing: 0)
    static let numberRed      = NsoBitmapFont(chars: numAlphabet,  png: "number_red",       metrics: "number",    spacing: 0)
    static let numberGreen    = NsoBitmapFont(chars: numAlphabet,  png: "number_green",     metrics: "number",    spacing: 0)
    static let numberOrange   = NsoBitmapFont(chars: numAlphabet,  png: "number_orange",    metrics: "number",    spacing: 0)

    private static var metricsCache: [String: [Glyph]] = [:]

    private let charIndex: [Character: Int]
    private let pngName: String
    private let metricsName: String
    private let spacing: Int
    private var glyphs: [Glyph] = []
    private var atlasCG: CGImage?
    private var glyphCGs: [Int: CGImage] = [:]
    private var glyphImages: [Int: Image] = [:]
    private var renderedCache: [String: UIImage] = [:]
    private var loaded = false
    private(set) var lineHeight: Int = 11

    init(chars: [Character], png: String, metrics: String, spacing: Int) {
        var map: [Character: Int] = [:]
        for (i, ch) in chars.enumerated() {
            if map[ch] == nil { map[ch] = i }
        }
        self.charIndex = map
        self.pngName = png
        self.metricsName = metrics
        self.spacing = spacing
    }

    private func ensureLoaded() {
        if loaded { return }
        loaded = true
        if let cached = Self.metricsCache[metricsName] {
            glyphs = cached
        } else if let url = Bundle.main.url(forResource: metricsName, withExtension: nil, subdirectory: "nso_assets/font_data"),
                  let data = try? Data(contentsOf: url), data.count >= 2 {
            let count = (Int(data[0]) << 8) | Int(data[1])
            var arr: [Glyph] = []
            arr.reserveCapacity(count)
            var off = 2
            for _ in 0..<count {
                guard off + 8 <= data.count else { break }
                let x = Int(Int16(bitPattern: (UInt16(data[off]) << 8) | UInt16(data[off + 1])))
                let y = Int(Int16(bitPattern: (UInt16(data[off + 2]) << 8) | UInt16(data[off + 3])))
                let w = Int(Int16(bitPattern: (UInt16(data[off + 4]) << 8) | UInt16(data[off + 5])))
                let h = Int(Int16(bitPattern: (UInt16(data[off + 6]) << 8) | UInt16(data[off + 7])))
                arr.append(Glyph(x: x, y: y, w: w, h: h))
                off += 8
            }
            Self.metricsCache[metricsName] = arr
            glyphs = arr
        }
        for g in glyphs {
            if g.h > lineHeight { lineHeight = g.h }
        }
        atlasCG = NsoAssetCache.shared.uiImage(subdir: "font", name: pngName)?.cgImage
    }

    func measureWidth(_ text: String) -> Int {
        ensureLoaded()
        guard !glyphs.isEmpty else { return text.count * 6 }
        var total = 0
        for ch in text {
            let id = charIndex[ch] ?? 0
            if id >= 0 && id < glyphs.count {
                total += glyphs[id].w + spacing
            }
        }
        return total
    }

    private func glyphCG(_ id: Int) -> CGImage? {
        if let cached = glyphCGs[id] { return cached }
        guard let cg = atlasCG, id >= 0, id < glyphs.count else { return nil }
        let g = glyphs[id]
        guard g.w > 0, g.h > 0 else { return nil }
        let rect = CGRect(x: g.x, y: g.y, width: g.w, height: g.h)
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard rect.width >= 1, rect.height >= 1, let sub = cg.cropping(to: rect) else { return nil }
        glyphCGs[id] = sub
        return sub
    }

    private func glyphImage(_ id: Int) -> Image? {
        if let cached = glyphImages[id] { return cached }
        guard let sub = glyphCG(id) else { return nil }
        let im = Image(decorative: sub, scale: 1.0).interpolation(.none)
        glyphImages[id] = im
        return im
    }

    /// Renders a crisp 1x pixel-art UIImage of `text` using authentic `NSOVTIDOL.jar` bitmap font glyphs (cached!).
    func renderUIImage(text: String, outline: NsoBitmapFont? = nil) -> UIImage? {
        guard !text.isEmpty else { return nil }
        let key = "\(outline?.pngName ?? "")|\(text)"
        if let cached = renderedCache[key] { return cached }
        ensureLoaded()
        outline?.ensureLoaded()
        guard !glyphs.isEmpty, atlasCG != nil else { return nil }

        let pad = outline != nil ? 1 : 0
        let totalW = max(1, measureWidth(text) + pad * 2)
        let totalH = max(1, lineHeight + pad * 2)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: totalW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .none

        // Note: CoreGraphics Y=0 is at bottom, so flip Y by drawing at `totalH - y - gh`!
        var curX = pad
        for ch in text {
            let id = charIndex[ch] ?? 0
            guard id >= 0 && id < glyphs.count else { continue }
            let g = glyphs[id]
            if g.w > 0 && g.h > 0 {
                let drawY = totalH - pad - g.h
                if let outF = outline, let outCg = outF.glyphCG(id) {
                    ctx.draw(outCg, in: CGRect(x: curX + 1, y: drawY, width: g.w, height: g.h))
                    ctx.draw(outCg, in: CGRect(x: curX - 1, y: drawY, width: g.w, height: g.h))
                    ctx.draw(outCg, in: CGRect(x: curX, y: drawY + 1, width: g.w, height: g.h))
                    ctx.draw(outCg, in: CGRect(x: curX, y: drawY - 1, width: g.w, height: g.h))
                }
                if let fgCg = glyphCG(id) {
                    ctx.draw(fgCg, in: CGRect(x: curX, y: drawY, width: g.w, height: g.h))
                }
            }
            curX += g.w + spacing
        }

        guard let outCG = ctx.makeImage() else { return nil }
        let ui = UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
        if renderedCache.count > 450 { renderedCache.removeAll(keepingCapacity: true) }
        renderedCache[key] = ui
        return ui
    }

    /// Draws authentic NSO bitmap pixel font directly onto `GraphicsContext`.
    /// `anchor`: 0 = left, 1 = right, 2 = center (matching `Class_gx.java`!).
    func draw(
        context: inout GraphicsContext,
        text: String,
        x: CGFloat,
        y: CGFloat,
        anchor: Int = 0,
        outline: NsoBitmapFont? = nil,
        scale: CGFloat = 1.0
    ) {
        guard !text.isEmpty else { return }
        ensureLoaded()
        outline?.ensureLoaded()
        guard !glyphs.isEmpty, atlasCG != nil else { return }

        let totalW = CGFloat(measureWidth(text)) * scale
        var curX: CGFloat
        if anchor == 1 {
            curX = x - totalW
        } else if anchor == 2 {
            curX = x - totalW * 0.5
        } else {
            curX = x
        }

        for ch in text {
            let id = charIndex[ch] ?? 0
            guard id >= 0 && id < glyphs.count else { continue }
            let g = glyphs[id]
            if g.w > 0 && g.h > 0 {
                let gw = CGFloat(g.w) * scale
                let gh = CGFloat(g.h) * scale
                if let outF = outline, let outIm = outF.glyphImage(id) {
                    context.draw(outIm, in: CGRect(x: curX + scale, y: y, width: gw, height: gh))
                    context.draw(outIm, in: CGRect(x: curX, y: y + scale, width: gw, height: gh))
                    context.draw(outIm, in: CGRect(x: curX - scale, y: y, width: gw, height: gh))
                    context.draw(outIm, in: CGRect(x: curX, y: y - scale, width: gw, height: gh))
                }
                if let im = glyphImage(id) {
                    context.draw(im, in: CGRect(x: curX, y: y, width: gw, height: gh))
                }
            }
            curX += CGFloat(g.w + spacing) * scale
        }
    }
}

/// Crisp SwiftUI View rendering authentic `NSOVTIDOL.jar` bitmap pixel fonts (`Class_gx`) with `.interpolation(.none)`!
struct NsoPixelText: View {
    let text: String
    var font: NsoBitmapFont = .tahoma7bWhite
    var outline: NsoBitmapFont? = .tahoma7Black
    var scale: CGFloat = 1.25
    var fallbackColor: Color = .white

    var body: some View {
        if let ui = font.renderUIImage(text: text, outline: outline) {
            Image(uiImage: ui)
                .interpolation(.none)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: ui.size.width * scale, maxHeight: ui.size.height * scale)
        } else {
            Text(text)
                .font(.system(size: 11 * scale, weight: .bold))
                .foregroundColor(fallbackColor)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .lineLimit(1)
        }
    }
}

// MARK: - 2. Exact 1:1 Port of `Class_hk.a(int)` & `Class_hk.a(Class_hm)` Background, Sun, Clouds & Weather Engine

enum NsoBackgroundEngine {
    // Exact `Class_cn.d[bgId][0..3]` decoded from `NSOVTIDOL-v1.0.18.jar`
    static let layers: [[Int]] = [
        [0, 0, 0, 0],     // 0: Kojin / Day
        [1, 1, 1, 1],     // 1: Village 1
        [0, 0, 0, 0],     // 2: Night
        [2, 2, 2, 2],     // 3: Tone / Sea
        [3, 3, 3, 3],     // 4: Plains
        [4, -1, -1, 4],   // 5: Cave
        [5, 5, 5, -1],    // 6: Snow / Winter
        [6, 6, 6, 5],     // 7: Thác Sương / Misty Lake
        [7, 7, -1, -1],   // 8: Dark Forest
        [8, 8, 8, 7],     // 9: Sunset / Đền Orochi
        [9, -1, -1, 8],   // 10: Underground
        [10, -1, -1, 9],  // 11: Canyon
        [11, -1, -1, -1], // 12: Mist
        [13, 13, -1, -1], // 13: Night Cave
        [14, 14, 14, -1], // 14: Sky Mountain
        [15, 15, -1, -1], // 15: Lava Cave
        [16, 16, 16, -1]  // 16: Dusk
    ]

    // Exact `Class_cn.i[bgId]` RGB sky colors from `nso_exact_tables.txt`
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

    /// Exact `Class_hk.a(int)` per-`bgId` vertical overlap offsets `(var1, var2, var3)` verified against `nso_exact_tables.txt`!
    private static func bgOverlapOffsets(_ bgId: Int) -> (v1: CGFloat, v2: CGFloat, v3: CGFloat) {
        switch bgId {
        case 4:  return (9, 6, 0)     // var1=ca[33]=9, var2=ca[20]=6
        case 6:  return (12, 0, 0)    // var1=ca[24]=12
        case 9:  return (16, 10, 6)   // var1=ca[21]=16, var2=ca[13]=10, var3=ca[20]=6 -> exact volcano+canyon horizon!
        case 13: return (60, 0, 0)    // var1=ca[34]=60
        default: return (0, 0, 0)
        }
    }

    private static func bgShifts(_ bgId: Int) -> [CGFloat] {
        if bgId == 5 || bgId == 10 {
            return [2.0, 2.0, 2.0, 2.0] // be=[1,1,1,1] -> >>1
        }
        return [2.0, 4.0, 8.0, 16.0] // be=[1,2,3,4] -> >>1, >>2, >>3, >>4
    }

    private static func loadBgLayer(bgId: Int, idx: Int, cache: NsoAssetCache) -> (Image, CGSize)? {
        var bname: String? = nil
        if bgId == 10 && (idx == 1 || idx == 2) {
            bname = "bg09"
        } else if bgId == 12 && idx == 3 {
            bname = "bg39"
        } else {
            let num = layers[bgId][idx]
            if num >= 0 { bname = "bg\(idx)\(num)" }
        }
        guard let name = bname,
              let ui = cache.uiImage(subdir: "bg", name: name),
              let im = cache.swiftImage(subdir: "bg", name: name),
              ui.size.width > 1 else { return nil }
        return (im, ui.size)
    }

    private static func tileHorizontally(ctx: inout GraphicsContext, im: Image, sz: CGSize, y: CGFloat, vw: CGFloat, camX: CGFloat, div: CGFloat) {
        guard sz.width > 0 else { return }
        let rawShift = -(camX / div).truncatingRemainder(dividingBy: sz.width)
        var bx = rawShift > 0 ? rawShift - sz.width : rawShift
        while bx < vw + sz.width {
            ctx.draw(im, in: CGRect(x: bx, y: y, width: sz.width, height: sz.height))
            bx += sz.width
        }
    }

    /// Exact 1:1 port of `Class_hk.a(Class_hm)` verified against `real_1_menu.png`, `real_3_kojin.png`, `real_4_orochi.png`, `direct_map10_kojin.png`, `direct_map22_tone.png`, and `direct_map72_thac.png`!
    static func paint(
        context: inout GraphicsContext,
        vw: CGFloat,
        vh: CGFloat,
        camX: CGFloat,
        bgId rawBgId: Int,
        mapId: Int,
        now: TimeInterval,
        gdl: Bool,
        scale: CGFloat,
        horizonVh: CGFloat? = nil
    ) {
        let cache = NsoAssetCache.shared
        context.drawLayer { (bgCtx: inout GraphicsContext) in
            bgCtx.scaleBy(x: scale, y: scale)
            if gdl {
                bgCtx.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(.black))
                return
            }

            let t = max(0, min(layers.count - 1, rawBgId))
            let effH = horizonVh ?? vh
            bgCtx.fill(Path(CGRect(x: 0, y: 0, width: vw, height: vh)), with: .color(skyColor(t)))

            var imgs: [(Image, CGSize)?] = [nil, nil, nil, nil]
            for i in 0..<4 {
                imgs[i] = loadBgLayer(bgId: t, idx: i, cache: cache)
            }
            let h0 = imgs[0]?.1.height ?? 0
            let h1 = imgs[1]?.1.height ?? 0
            let h2 = imgs[2]?.1.height ?? 0
            let h3 = imgs[3]?.1.height ?? 0

            // Exact Class_hk.a(int) Y-coordinate formulas (lines 756-864 of Class_hk.java)
            var bd: CGFloat = effH - (h0 + h1 + h2) + 11
            var bz: CGFloat = effH - h0
            var bv: CGFloat = bz - h1
            var ch: CGFloat = bv - h2
            var ba: CGFloat = bv - h3 - 10
            var bk: CGFloat = bz
            var cg: CGFloat = bv

            if t >= 2 && t <= 13 {
                let (v1, v2, v3) = bgOverlapOffsets(t)
                bk = effH - h0
                var acc = bk
                if h1 > 0 { acc = acc - h1 + v1 }
                cg = acc
                if h3 > 0 { acc = acc - h3 + v3 }
                ba = acc
                bd = acc
                if h2 > 0 { ch = cg - h2 + v2 }
                if t == 2 { bd = effH }
            }

            if t == 14 {
                bk = effH - h0
                cg = bk - h1
            } else if t == 15 {
                bk = effH - h0
                cg = bk - h1 + 100
            } else if t == 16 {
                bk = effH - h0
                cg = bk - h1 + 100
            }

            // Exact `var10` horizon shift (lines 801-827): anchors horizon cleanly to 2/3 of effective viewport height!
            var var10: CGFloat = (t >= 2 && t <= 12) ? (2.0 * effH / 3.0 - cg) : (2.0 * effH / 3.0 - bv)
            if var10 < 0 { var10 = 0 }
            if mapId != 48 && mapId != 51 { bk += var10 }
            if t >= 2 && t <= 6 { cg += var10 }
            bd += var10
            bz += var10
            bv += var10
            ch += var10
            ba += var10

            if t == 8 {
                bk = effH - 50
                cg = effH - 50
            }
            if t == 10 && h3 > 0 {
                ba = ch - h3
            }
            if t == 11 || t == 12 {
                ba = 0
            }

            // Sun / Moon & Cloud selection (lines 720-751)
            let sunName: String? = (t <= 1) ? "sun0" : (t == 2 ? "sun1" : nil)
            let cloudName: String?
            if t <= 1 {
                cloudName = "cl0"
            } else if t == 2 {
                cloudName = "cl1"
            } else if t == 7 || t == 11 || t == 12 {
                cloudName = (mapId == 20) ? nil : "cl0"
            } else if t == 13 || t == 15 {
                cloudName = "cl2"
            } else {
                cloudName = nil
            }

            let sunX = 3.0 * vw / 4.0
            let sunY = (t == 2) ? (bd / 5.0) : (bd / 3.0)
            let shifts = bgShifts(t)

            if t <= 1 {
                // Exact `Class_hk.java:1492-1562`: bg0 -> bg1 -> bg3 -> SUN -> CLOUDS -> bg2 (village IN FRONT of clouds/sun!)
                if let (im, sz) = imgs[0] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: bz, vw: vw, camX: camX, div: 2.0) }
                if let (im, sz) = imgs[1] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: bv, vw: vw, camX: camX, div: 4.0) }
                if let (im, sz) = imgs[3] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: ba, vw: vw, camX: camX, div: 16.0) }
                if let sn = sunName, let sunUi = cache.uiImage(subdir: "bg", name: sn), let sunIm = cache.swiftImage(subdir: "bg", name: sn) {
                    bgCtx.draw(sunIm, in: CGRect(x: sunX - sunUi.size.width * 0.5, y: sunY - sunUi.size.height * 0.5, width: sunUi.size.width, height: sunUi.size.height))
                }
                if let cn = cloudName, let cui = cache.uiImage(subdir: "bg", name: cn), let cim = cache.swiftImage(subdir: "bg", name: cn) {
                    let drift = CGFloat(now * 5.0)
                    for ci in 0..<2 {
                        let span = vw + cui.size.width * 2
                        let baseX = (ci == 0 ? vw / 3.0 : 2.0 * vw / 3.0) + drift * (ci == 0 ? 1.0 : 0.75)
                        let cx = baseX.truncatingRemainder(dividingBy: span) - cui.size.width * 0.5
                        let cy = (ci == 0 ? bd / 2.0 - 8.0 : bd / 2.0 + 8.0)
                        bgCtx.draw(cim, in: CGRect(x: cx - cui.size.width * 0.5, y: cy - cui.size.height * 0.5, width: cui.size.width, height: cui.size.height))
                    }
                }
                if let (im, sz) = imgs[2] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: ch, vw: vw, camX: camX, div: 8.0) }
            } else if t <= 6 {
                // Exact `Class_hk.java:1563-1635`: SUN -> CLOUDS -> bg3 -> bg2 -> bg1 -> bg0
                if let sn = sunName, let sunUi = cache.uiImage(subdir: "bg", name: sn), let sunIm = cache.swiftImage(subdir: "bg", name: sn) {
                    bgCtx.draw(sunIm, in: CGRect(x: sunX - sunUi.size.width * 0.5, y: sunY - sunUi.size.height * 0.5, width: sunUi.size.width, height: sunUi.size.height))
                }
                if let cn = cloudName, let cui = cache.uiImage(subdir: "bg", name: cn), let cim = cache.swiftImage(subdir: "bg", name: cn) {
                    let drift = CGFloat(now * 4.5)
                    let count = (t == 2) ? 5 : 2
                    for ci in 0..<count {
                        let span = vw + cui.size.width * 2
                        let cx = ((CGFloat(ci) * (span / CGFloat(count)) + drift).truncatingRemainder(dividingBy: span)) - cui.size.width * 0.5
                        let cy = max(16, bd / 3.0 + CGFloat((ci % 3) - 1) * 14.0)
                        bgCtx.draw(cim, in: CGRect(x: cx - cui.size.width * 0.5, y: cy - cui.size.height * 0.5, width: cui.size.width, height: cui.size.height))
                    }
                }
                if t != 2 {
                    if let (im, sz) = imgs[3] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: ba, vw: vw, camX: camX, div: shifts[3]) }
                    if let (im, sz) = imgs[2] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: ch, vw: vw, camX: camX, div: shifts[2]) }
                    if let (im, sz) = imgs[1] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: cg, vw: vw, camX: camX, div: shifts[1]) }
                    if let (im, sz) = imgs[0] { tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: bk, vw: vw, camX: camX, div: shifts[0]) }
                }
            } else {
                // Exact `Class_hk.java:1636-1750` (bgId 7..16, including bgId=9 Sân sau đền Orochi & bgId=7 Thác Sương!)
                if t != 8, let (im, sz) = imgs[3] {
                    let y3 = (t == 11 || t == 12) ? (vh - sz.height) : ba
                    tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: y3, vw: vw, camX: camX, div: shifts[3])
                }
                if t != 8 && t != 11 && t != 12, let (im, sz) = imgs[2] {
                    let y2 = (t == 14) ? (ch + 12) : ch
                    tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: y2, vw: vw, camX: camX, div: shifts[2])
                }
                if t != 11 && t != 12 && mapId != 52, let (im, sz) = imgs[1] {
                    tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: cg, vw: vw, camX: camX, div: shifts[1])
                }
                if let (im, sz) = imgs[0] {
                    tileHorizontally(ctx: &bgCtx, im: im, sz: sz, y: bk, vw: vw, camX: camX, div: shifts[0])
                }
                if let cn = cloudName, let cui = cache.uiImage(subdir: "bg", name: cn), let cim = cache.swiftImage(subdir: "bg", name: cn) {
                    let drift = CGFloat(now * 5.0)
                    let yOff: CGFloat = (t == 13 || t == 15) ? 130.0 : 0.0
                    for ci in 0..<2 {
                        let span = vw + cui.size.width * 2
                        let cx = ((CGFloat(ci) * (span * 0.5) + drift).truncatingRemainder(dividingBy: span)) - cui.size.width * 0.5
                        let cy = max(12, bd / 2.0 + CGFloat(ci == 0 ? -8 : 8) - yOff)
                        bgCtx.draw(cim, in: CGRect(x: cx - cui.size.width * 0.5, y: cy - cui.size.height * 0.5, width: cui.size.width, height: cui.size.height))
                    }
                }
            }

            // Extend bottom ground layer smoothly if `effH < vh` (tall screens) so there is never a sky band beneath the grass!
            if effH < vh {
                let bottomFillY = (t <= 1 ? bz : bk) + h0 - 2
                if bottomFillY < vh {
                    if let (im0, sz0) = imgs[0], sz0.height > 2 {
                        let rawShift = -(camX / shifts[0]).truncatingRemainder(dividingBy: sz0.width)
                        var bx = rawShift > 0 ? rawShift - sz0.width : rawShift
                        while bx < vw + sz0.width {
                            bgCtx.draw(im0, in: CGRect(x: bx, y: bottomFillY, width: sz0.width, height: vh - bottomFillY + 4))
                            bx += sz0.width
                        }
                    }
                }
            }

            // Authentic falling weather particles (`Class_eb` — autumn leaves `u/cobay.png` 16x40 [4 frames of 16x10] on Orochi `bgId=9`, snowflakes `u/tuyet.png` 5x15 [3 frames of 5x5] on Snow `bgId=6`!)
            if t == 9 {
                for i in 0..<7 {
                    let frame = (Int(now * 6.0) + i) % 4
                    if let leaf = cache.crop(subdir: "u", sheet: "cobay", rect: CGRect(x: 0, y: frame * 10, width: 16, height: 10), cacheKey: "cobay_\(frame)") {
                        let seed = Double(i) * 1.73 + 0.5
                        let px = CGFloat(((now * 16.0 + seed * 97.0)).truncatingRemainder(dividingBy: Double(vw + 40))) - 20
                        let py = CGFloat(((now * 22.0 + seed * 61.0)).truncatingRemainder(dividingBy: Double(vh + 30))) - 15
                        bgCtx.draw(leaf, in: CGRect(x: px, y: py, width: 14, height: 9))
                    }
                }
            } else if t == 6 {
                for i in 0..<18 {
                    let frame = i % 3
                    if let snow = cache.crop(subdir: "u", sheet: "tuyet", rect: CGRect(x: 0, y: frame * 5, width: 5, height: 5), cacheKey: "tuyet_\(frame)") {
                        let seed = Double(i) * 2.17 + 0.3
                        let px = CGFloat(((now * 10.0 + seed * 73.0 + sin(now + seed) * 12.0)).truncatingRemainder(dividingBy: Double(vw + 20)))
                        let py = CGFloat(((now * 26.0 + seed * 49.0)).truncatingRemainder(dividingBy: Double(vh + 20)))
                        bgCtx.draw(snow, in: CGRect(x: px, y: py, width: 5, height: 5))
                    }
                }
            }
        }
    }
}

// MARK: - 3. Exact 1:1 Port of `Class_cs.m(tileId)` + `Class_cs.b()` + `Class_cs.a()` TileMap Engine

final class NsoTileMapEngine {
    static let shared = NsoTileMapEngine()

    // Exact `Class_cs.am` bitmask flags decoded from `cs_am_constants.txt`!
    static let T_TOP:        Int32 = 2
    static let T_LEFT:       Int32 = 4
    static let T_RIGHT:      Int32 = 8
    static let T_TREE:       Int32 = 16
    static let T_WATERFALL:  Int32 = 32
    static let T_WATERFLOW:  Int32 = 64
    static let T_TOPFALL:    Int32 = 128
    static let T_OUTSIDE:    Int32 = 256
    static let T_DOWN1PIXEL: Int32 = 512
    static let T_BRIDGE:     Int32 = 1024
    static let T_UNDERWATER: Int32 = 2048
    static let T_BOTTOM:     Int32 = 4096

    struct CompiledMap {
        let w: Int
        let h: Int
        let tiles: [UInt8]
        let types: [Int32]
        let fillTileZeroBased: Int // Exact `Class_cs.av` for subterranean bottom fill!
    }

    private var compiledCache: [String: CompiledMap] = [:]

    /// Exact authentic `(tileId, bgId)` defaults for offline map browsing & initial load before server override.
    static func defaultMapMeta(mapId: Int) -> (tileId: Int, bgId: Int) {
        switch mapId {
        case 1, 10, 17, 32, 43, 48: return (1, 0)
        case 2, 3, 4, 5, 6, 11, 12: return (1, 0)
        case 22, 23, 24, 25, 26:    return (2, 3) // Làng Tone & sea maps
        case 27, 28, 29, 30, 31:    return (2, 0) // Làng Haruna & forest waterfalls
        case 38, 39, 40:            return (2, 9)
        case 56, 57, 58, 59:        return (1, 9) // Đền Orochi & Sân sau đền Orochi!
        case 60, 61, 65, 68, 70:    return (3, 6) // Snow mountain maps
        case 72, 73, 74, 75:        return (2, 7) // Thác Sương
        case 91, 92, 93, 94, 105, 114, 125, 134: return (4, 5) // Caves
        default:
            // Auto-detect valid tileset from max tile value in bundled map!
            if let m = NsoAssetCache.shared.map(mapId) {
                let mx = Int(m.tiles.max() ?? 1)
                if mx > 120 { return (2, 0) }
            }
            return (1, 0)
        }
    }

    func compiledMap(mapId: Int, tileId rawTileId: Int) -> CompiledMap? {
        let tid = max(1, min(5, rawTileId))
        let key = "\(mapId)_\(tid)"
        if let c = compiledCache[key] { return c }
        guard let raw = NsoAssetCache.shared.map(mapId) else { return nil }

        let total = raw.w * raw.h
        var types = [Int32](repeating: 0, count: total)
        var av: Int = -1

        // Exact 1:1 port of `Class_cs.m(tileId)` (lines 8282-8793 of Class_cs.java)!
        for i in 0..<total {
            let v = Int(raw.tiles[i])
            if v == 0 { continue }

            switch tid {
            case 1:
                if v == 22 { av = v - 1 }
                if [1,2,3,4,5,6,7,36,37,54,91,92,93,94,73,74,97,98,116,117,118,120,61].contains(v) { types[i] |= Self.T_TOP }
                if [2,3,4,5,6,20,21,22,23,36,37,38,39,61].contains(v) { types[i] |= Self.T_BOTTOM }
                if [8,9,10,12,13,14,30].contains(v) { types[i] |= Self.T_TREE }
                if v == 17 { types[i] |= Self.T_WATERFALL }
                if v == 18 { types[i] |= Self.T_TOPFALL }
                if [37,38,61].contains(v) { types[i] |= Self.T_LEFT }
                if [36,39,61].contains(v) { types[i] |= Self.T_RIGHT }
                if v == 19 {
                    types[i] |= Self.T_WATERFLOW
                    if i >= raw.w && (types[i - raw.w] & Self.T_BOTTOM) != 0 { types[i] |= Self.T_BOTTOM }
                }
                if v == 35 { types[i] |= Self.T_UNDERWATER }
                if v == 7 { types[i] |= Self.T_BRIDGE }
                if v == 32 || v == 33 || v == 34 { types[i] |= Self.T_OUTSIDE }

            case 2:
                if v == 22 || v == 103 || v == 111 { av = v - 1 }
                if [1,2,3,4,5,6,7,36,37,54,61,73,76,77,78,79,82,83,98,99,100,102,103,108,109,110,112,113,116,117,125,126,127,129,130].contains(v) { types[i] |= Self.T_TOP }
                if [1,3,4,5,6,20,21,22,23,36,37,38,39,55,109,111,112,113,114,115,116,127,129,130].contains(v) { types[i] |= Self.T_BOTTOM }
                if [8,9,10,12,13,14,30,135].contains(v) { types[i] |= Self.T_TREE }
                if v == 17 { types[i] |= Self.T_WATERFALL }
                if v == 18 { types[i] |= Self.T_TOPFALL }
                if [61,37,38,127,130,131].contains(v) { types[i] |= Self.T_LEFT }
                if [61,36,39,127,129,132].contains(v) { types[i] |= Self.T_RIGHT }
                if v == 19 || v == 134 {
                    types[i] |= Self.T_WATERFLOW
                    if i >= raw.w && (types[i - raw.w] & Self.T_BOTTOM) != 0 { types[i] |= Self.T_BOTTOM }
                }
                if v == 35 { types[i] |= Self.T_UNDERWATER }
                if v == 7 { types[i] |= Self.T_BRIDGE }
                if v == 32 || v == 33 || v == 34 { types[i] |= Self.T_OUTSIDE }

            case 3:
                if [12,51,88,116,128].contains(v) { av = v - 1 }
                if v == 109 || v == 110 { av = v }
                if [1,2,3,4,5,6,7,11,14,17,43,51,63,65,67,68,71,72,83,84,85,87,91,94,97,98,106,107,111,113,117,118,119,125,126,129,130,131,133,136,138,139,142].contains(v) { types[i] |= Self.T_TOP }
                if [124,116,123,44,12,15,16,45,10,9].contains(v) { types[i] |= Self.T_BOTTOM }
                if v == 23 { types[i] |= Self.T_WATERFALL }
                if v == 24 { types[i] |= Self.T_TOPFALL }
                if [6,15,51,95,97,106,111,123,125,138,140].contains(v) { types[i] |= Self.T_LEFT }
                if [7,16,51,96,98,107,111,124,126,139,141].contains(v) { types[i] |= Self.T_RIGHT }
                if v == 25 {
                    types[i] |= Self.T_WATERFLOW
                    if i >= raw.w && (types[i - raw.w] & Self.T_BOTTOM) != 0 { types[i] |= Self.T_BOTTOM }
                }
                if v == 34 { types[i] |= Self.T_UNDERWATER }
                if v == 17 { types[i] |= Self.T_BRIDGE }
                if [33,103,104,105,26].contains(v) { types[i] |= Self.T_OUTSIDE }

            case 4:
                if [1,2,3,4,5,6,9,10,79,80,13,14,43,44,45,50].contains(v) { types[i] |= Self.T_TOP }
                if v == 9 || v == 11 { types[i] |= Self.T_LEFT }
                if v == 10 || v == 12 { types[i] |= Self.T_RIGHT }
                if v == 13 || v == 14 { types[i] |= Self.T_BRIDGE }
                if v == 76 || v == 77 {
                    types[i] |= Self.T_WATERFLOW
                    if v == 78 { types[i] |= Self.T_BOTTOM }
                }

            case 5:
                if [6,7,8,36,50,51,55,56,57,58,59,91,70,77,73,74,75,78,117,118,130].contains(v) { types[i] |= Self.T_TOP }
                if v == 6 || v == 117 { types[i] |= Self.T_LEFT }
                if v == 11 || v == 10 { types[i] |= Self.T_WATERFALL }
                if v == 12 || v == 13 { types[i] |= Self.T_WATERFLOW }
                if v == 7 || v == 117 { types[i] |= Self.T_RIGHT }

            default: break
            }
        }

        let entry = CompiledMap(w: raw.w, h: raw.h, tiles: raw.tiles, types: types, fillTileZeroBased: av)
        compiledCache[key] = entry
        return entry
    }

    private func tileVal(_ map: CompiledMap, c: Int, r: Int) -> Int {
        guard c >= 0 && c < map.w && r >= 0 && r < map.h else { return 0 }
        return Int(map.tiles[r * map.w + c])
    }

    private func tileType(_ map: CompiledMap, c: Int, r: Int) -> Int32 {
        guard c >= 0 && c < map.w && r >= 0 && r < map.h else { return 0 }
        return map.types[r * map.w + c]
    }

    /// Exact 1:1 port of `Class_cs.b(Class_hm)` (Terrain Pass 1 — BEFORE entities)!
    func paintPass1(
        context: inout GraphicsContext,
        map: CompiledMap,
        tileId: Int,
        camX: CGFloat,
        camY: CGFloat,
        vw: CGFloat,
        vh: CGFloat,
        animTick: Int,
        dark: Bool
    ) {
        let cache = NsoAssetCache.shared
        let c0 = max(0, Int(floor(camX / 24.0)))
        let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24.0)))
        let r0 = max(0, Int(floor(camY / 24.0)))
        let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24.0)))
        guard r0 <= r1 && c0 <= c1 else { return }

        let wfFast = animTick % 4
        let wfSlow = (animTick % 8) >> 1

        for c in c0...c1 {
            for r in r0...r1 {
                let rawV = Int(map.tiles[r * map.w + c])
                let v0 = rawV - 1 // 0-based index in `t/<tid>.png`
                let tt = map.types[r * map.w + c]

                // Exact `Class_cs.java:2793`: skip T_OUTSIDE (drawn in Pass 3 over hero!)
                if (tt & Self.T_OUTSIDE) != 0 { continue }

                let dx = CGFloat(c * 24) - camX
                let dy = CGFloat(r * 24) - camY

                // Special tileset-specific water / waterfall / submerged cliff rules (`Class_cs.java:2794-3004`)
                if !dark {
                    if tileId == 4 && (tt & Self.T_WATERFLOW) != 0 {
                        let above = tileVal(map, c: c, r: r - 1) - 1
                        var subIdx = above
                        if above == 15 { subIdx = 17 }
                        else if above == 5 { subIdx = 7 }
                        else if above == 18 || above == 22 || above == 15 { subIdx = 17 }
                        else if above == 44 || above == 52 || above == 51 { subIdx = 56 }
                        else if [24, 23, 20, 21, 19, 12, 13].contains(above) { continue }
                        if subIdx >= 0, let im = cache.tile(tileId: tileId, index: subIdx + 1, dark: false) {
                            context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                        }
                        continue
                    }

                    if tileId == 1 {
                        if (tt & Self.T_WATERFALL) != 0 {
                            if let wf = cache.waterFrame(sheet: "wtf", frame: wfFast) {
                                context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if (tt & Self.T_TOPFALL) != 0 {
                            if let twf = cache.waterFrame(sheet: "twtf", frame: wfFast) {
                                context.draw(twf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if (tt & Self.T_WATERFLOW) != 0 || (tt & Self.T_UNDERWATER) != 0 {
                            let aboveT = tileType(map, c: c, r: r - 1)
                            if (aboveT & Self.T_WATERFALL) != 0 {
                                if let wf = cache.waterFrame(sheet: "wtf", frame: wfFast) {
                                    context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                }
                                continue
                            }
                            if (aboveT & Self.T_BOTTOM) != 0 {
                                // `am[142] = 504 = 21 * 24` -> tile index 22 (golden earth wall behind water!)
                                if let im = cache.tile(tileId: 1, index: 22, dark: false) {
                                    context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                }
                                continue
                            }
                        }
                    }

                    if tileId == 2 {
                        if (tt & Self.T_WATERFALL) != 0 {
                            if let wf = cache.waterFrame(sheet: "wtf", frame: wfSlow) {
                                context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if v0 == 17 { // T_TOPFALL
                            if let twf = cache.waterFrame(sheet: "twtf", frame: wfSlow) {
                                context.draw(twf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if v0 == 133 {
                            if let im = cache.tile(tileId: 2, index: 133, dark: false) {
                                context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if (tt & Self.T_WATERFLOW) != 0 || (tt & Self.T_UNDERWATER) != 0 {
                            let aboveT = tileType(map, c: c, r: r - 1)
                            if (aboveT & Self.T_WATERFALL) != 0 {
                                if let wf = cache.waterFrame(sheet: "wtf", frame: wfFast) {
                                    context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                }
                                continue
                            }
                            if (aboveT & Self.T_BOTTOM) != 0 {
                                var subV = tileVal(map, c: c, r: r - 1)
                                if subV == 55 { subV = 54 }
                                else if subV == 19 || subV == 35 {
                                    let a2 = tileVal(map, c: c, r: r - 2)
                                    subV = (a2 == 55) ? 54 : (a2 < 40 ? 21 : a2)
                                } else if subV < 40 {
                                    subV = 21
                                } else {
                                    subV = 110
                                }
                                if let im = cache.tile(tileId: 2, index: subV, dark: false) {
                                    context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                }
                                continue
                            }
                        }
                    }

                    if tileId == 3 {
                        if (tt & Self.T_WATERFALL) != 0 {
                            if let wf = cache.waterFrame(sheet: "wtf", frame: wfSlow) {
                                context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if v0 == 23 {
                            if let twf = cache.waterFrame(sheet: "twtf", frame: wfSlow) {
                                context.draw(twf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                            }
                            continue
                        }
                        if (tt & Self.T_WATERFLOW) != 0 || (tt & Self.T_UNDERWATER) != 0 {
                            let aboveT = tileType(map, c: c, r: r - 1)
                            if (aboveT & Self.T_WATERFALL) != 0 {
                                if let wf = cache.waterFrame(sheet: "wtf", frame: wfFast) {
                                    context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                }
                                continue
                            }
                            if (aboveT & Self.T_BOTTOM) != 0 {
                                var subV = tileVal(map, c: c, r: r - 1)
                                if subV == 25 { subV = tileVal(map, c: c, r: r - 2) }
                                if subV == 45 { subV = 44 }
                                if subV > 0, let im = cache.tile(tileId: 3, index: subV, dark: false) {
                                    context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                                }
                                continue
                            }
                        }
                    }

                    if tileId == 5 && (tt & Self.T_WATERFALL) != 0 {
                        if let wf = cache.waterFrame(sheet: "wtf", frame: wfSlow) {
                            context.draw(wf, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                        }
                        continue
                    }
                }

                // Exact `Class_cs.java:3005-3024`: Tree depth parallax + normal tile draw!
                if !dark && (tt & Self.T_TREE) != 0 {
                    let rel = dx - vw * 0.5
                    let px = rel * (22.0 / 24.0) + vw * 0.5
                    if rawV > 0, let im = cache.tile(tileId: tileId, index: rawV, dark: false) {
                        context.draw(im, in: CGRect(x: px, y: dy, width: 24, height: 24))
                    }
                } else if rawV > 0, let im = cache.tile(tileId: tileId, index: rawV, dark: dark) {
                    context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                }
            }
        }
    }

    /// Exact 1:1 port of `Class_cs.a(Class_hm)` (Foreground Water, Outside Overlay, AND Below-Map Ground/Waterfall Extension — AFTER entities)!
    func paintPass3(
        context: inout GraphicsContext,
        map: CompiledMap,
        tileId: Int,
        mapId: Int,
        camX: CGFloat,
        camY: CGFloat,
        vw: CGFloat,
        vh: CGFloat,
        animTick: Int,
        dark: Bool
    ) {
        let cache = NsoAssetCache.shared
        let c0 = max(0, Int(floor(camX / 24.0)))
        let c1 = min(map.w - 1, Int(ceil((camX + vw) / 24.0)))
        let r0 = max(0, Int(floor(camY / 24.0)))
        let r1 = min(map.h - 1, Int(ceil((camY + vh) / 24.0)))
        guard r0 <= r1 && c0 <= c1 else { return }

        let waterSheet = (tileId == 4) ? "wts1" : "wts"
        let wsFrame = (animTick % 8) >> 2
        let wfFast = animTick % 4

        if !dark {
            for c in c0...c1 {
                for r in r0...r1 {
                    let tt = map.types[r * map.w + c]
                    let dx = CGFloat(c * 24) - camX
                    let dy = CGFloat(r * 24) - camY

                    if (tt & Self.T_UNDERWATER) != 0 {
                        if let uwt = cache.swiftImage(subdir: "t", name: "uwt") {
                            context.draw(uwt, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                        }
                    }
                    if (tt & Self.T_WATERFLOW) != 0 {
                        if let wim = cache.waterFrame(sheet: waterSheet, frame: wsFrame) {
                            context.draw(wim, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                        }
                    }
                    if (tt & Self.T_OUTSIDE) != 0 {
                        let rawV = Int(map.tiles[r * map.w + c])
                        if rawV > 0, let im = cache.tile(tileId: tileId, index: rawV, dark: false) {
                            context.draw(im, in: CGRect(x: dx, y: dy, width: 24, height: 24))
                        }
                    }
                }
            }
        }

        // Exact `Class_cs.java:2375-2421`: Extend bottom earth (`av`) / waterfall cleanly below map row `h - 1` so screen bottom NEVER cuts to black!
        let mapBottomY = CGFloat(map.h * 24) - camY
        if tileId != 4 && mapBottomY < vh + 24 {
            let lastRow = map.h - 1
            let extraRows = max(4, Int(ceil((vh - mapBottomY) / 24.0)) + 1)
            let fillTile = (mapId == 64) ? 115 : map.fillTileZeroBased
            for c in c0...c1 {
                let dx = CGFloat(c * 24) - camX
                let lastT = map.types[lastRow * map.w + c]
                let lastV0 = Int(map.tiles[lastRow * map.w + c]) - 1
                if !dark && (lastT & Self.T_WATERFALL) != 0 {
                    if let wf = cache.waterFrame(sheet: "wtf", frame: wfFast) {
                        for er in 1...extraRows {
                            context.draw(wf, in: CGRect(x: dx, y: CGFloat((lastRow + er) * 24) - camY, width: 24, height: 24))
                        }
                    }
                } else {
                    var extIdx = lastV0
                    if (lastT & Self.T_TOP) != 0 || (lastT & Self.T_WATERFLOW) != 0 || extIdx < 0 {
                        extIdx = fillTile >= 0 ? fillTile : (tileId == 1 ? 21 : 21)
                    }
                    if extIdx >= 0, let im = cache.tile(tileId: tileId, index: extIdx + 1, dark: dark) {
                        for er in 1...extraRows {
                            context.draw(im, in: CGRect(x: dx, y: CGFloat((lastRow + er) * 24) - camY, width: 24, height: 24))
                        }
                    }
                }
            }
        }
    }
}
