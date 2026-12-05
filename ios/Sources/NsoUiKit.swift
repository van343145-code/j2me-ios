import SwiftUI
import UIKit

// MARK: - Exact `NSOVTIDOL-v1.0.18.jar` (`Class_dw.java` + `ZModForm.java`) Palette

enum NsoPalette {
    // Verified directly from `MicroRealCapture` dump (`nso_exact_tables.txt`)!
    static let dwPanelFill    = Color(red: 0x64 / 255.0, green: 0x22 / 255.0, blue: 0x00 / 255.0) // 0x642200 (Class_dw.d)
    static let dwBtnFill      = Color(red: 0x3C / 255.0, green: 0x14 / 255.0, blue: 0x00 / 255.0) // 0x3C1400 (Class_dw.b)
    static let dwBtnFocus     = Color(red: 0x92 / 255.0, green: 0x32 / 255.0, blue: 0x00 / 255.0) // 0x923200 (Class_dw.c)
    static let dwOrange       = Color(red: 0xE8 / 255.0, green: 0x4F / 255.0, blue: 0x00 / 255.0) // 0xE84F00 (Class_dw.e)
    static let dwSilverRim    = Color(red: 0xD4 / 255.0, green: 0xD4 / 255.0, blue: 0xD4 / 255.0) // 0xD4D4D4 (Class_dw.g[19])
    static let dwInnerRim     = Color(red: 0x57 / 255.0, green: 0x49 / 255.0, blue: 0x49 / 255.0) // 0x574949 (Class_dw.g[20])

    static let screenBg       = Color(red: 0.08, green: 0.04, blue: 0.01)
    static let panelWood      = dwPanelFill
    static let panelWoodInner = Color(red: 0.34, green: 0.13, blue: 0.02)
    static let sectionFill    = dwBtnFill                                                          // 0x3C1400 (ZModForm e.info)
    static let sectionBorder  = Color(red: 0x9C / 255.0, green: 0x72 / 255.0, blue: 0x40 / 255.0) // 0x9C7240
    static let rowFill        = Color(red: 0x54 / 255.0, green: 0x21 / 255.0, blue: 0x04 / 255.0) // 0x542104 (ZModForm entry)
    static let rowFocusFill   = Color(red: 0x78 / 255.0, green: 0x3C / 255.0, blue: 0x12 / 255.0) // 0x783C12
    static let rowBorder      = Color(red: 0x8C / 255.0, green: 0x5C / 255.0, blue: 0x2E / 255.0) // 0x8C5C2E
    static let rowFocusBorder = Color(red: 1.000, green: 0.812, blue: 0.314)                       // 0xFFCF50
    static let inputWell      = Color(red: 0.215, green: 0.095, blue: 0.035)
    static let inputBorder    = Color(red: 0.340, green: 0.180, blue: 0.090)
    static let yellowInput    = Color(red: 1.000, green: 0.910, blue: 0.220)                       // Class_ff yellow input text
    static let goldTitle      = Color(red: 1.000, green: 0.800, blue: 0.180)
    static let creamText      = Color(red: 0.980, green: 0.940, blue: 0.840)
    static let mutedCream     = Color(red: 0.820, green: 0.720, blue: 0.560)
    static let badgeWood      = Color(red: 0.240, green: 0.090, blue: 0.015)
    static let badgeBorder    = Color(red: 0.840, green: 0.660, blue: 0.380)
    static let onlineGreen    = Color(red: 0.320, green: 0.940, blue: 0.360)
}

// MARK: - Orientation Switcher (1-tap Landscape 420x320 <-> Portrait)

enum NsoOrientationHelper {
    static func setLandscape(_ landscape: Bool) {
        if #available(iOS 16.0, *) {
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
            let mask: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        } else {
            let val = landscape ? UIInterfaceOrientation.landscapeRight.rawValue : UIInterfaceOrientation.portrait.rawValue
            UIDevice.current.setValue(val, forKey: "orientation")
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

// MARK: - Authentic Animated Kojin Sky + Sun + Clouds + Mountains + Village + Rolling Green Hills Backdrop (`real_1_menu.png` & `real_2_login.png` 1:1!)

struct NsoScenicBackdrop: View {
    var bgId: Int = 0
    var scrollSpeed: Double = 14.0
    var dimOpacity: Double = 0.0
    var paused: Bool = false

    var body: some View {
        if paused {
            Color.black.ignoresSafeArea()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
                Canvas { ctx, sz in
                    let scale: CGFloat = sz.width > sz.height
                        ? max(1.15, sz.height / 320.0)
                        : max(1.35, sz.height / 370.0)
                    let vw = sz.width / scale
                    let vh = sz.height / scale
                    NsoBackgroundEngine.paint(
                        context: &ctx,
                        vw: vw,
                        vh: vh,
                        camX: CGFloat(tl.date.timeIntervalSince1970 * scrollSpeed),
                        bgId: bgId,
                        mapId: 10,
                        now: tl.date.timeIntervalSince1970,
                        gdl: false,
                        scale: scale,
                        horizonVh: min(vh, 330.0)
                    )
                }
            }
            .ignoresSafeArea()
            .overlay(Color.black.opacity(dimOpacity).ignoresSafeArea())
        }
    }
}

// MARK: - Crisp Outlined Text

struct NsoOutlinedLabel: View {
    let text: String
    var size: CGFloat = 12
    var color: Color = .white
    var bold: Bool = true
    var monospaced: Bool = false

    var body: some View {
        let f: Font = monospaced
            ? .system(size: size, weight: bold ? .bold : .semibold, design: .monospaced)
            : .system(size: size, weight: bold ? .bold : .semibold)
        Text(text)
            .font(f)
            .foregroundColor(color)
            .shadow(color: .black.opacity(0.95), radius: 0, x: 1, y: 1)
            .shadow(color: .black.opacity(0.85), radius: 0, x: -0.8, y: 0)
    }
}

// MARK: - Authentic 4x Retina iOS 9-Slice Cloud Button (`hd/btnl.png` & `hd/btnlf.png` 280x88 — exact `ninja1.jpg` & `ninja2.jpg`!)

struct NsoCloudBg: View {
    var selected: Bool = false

    var body: some View {
        let name = selected ? "btnlf" : "btnl"
        if let raw = NsoAssetCache.shared.uiImage(subdir: "hd", name: name) {
            let s = max(1.0, raw.size.width / 70.0)
            let sliced = raw.resizableImage(
                withCapInsets: UIEdgeInsets(top: 6 * s, left: 11 * s, bottom: 6 * s, right: 11 * s),
                resizingMode: .stretch
            )
            Image(uiImage: sliced)
                .interpolation(.medium)
                .resizable()
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(selected ? NsoPalette.dwBtnFocus : NsoPalette.dwBtnFill)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? NsoPalette.rowFocusBorder : NsoPalette.sectionBorder, lineWidth: 1))
        }
    }
}

struct NsoCloudButton: View {
    let title: String
    var selected: Bool = false
    var textColor: Color? = nil
    var fontSize: CGFloat = 12
    var height: CGFloat = 28
    var expand: Bool = false
    let action: () -> Void

    private var pixelFont: NsoBitmapFont {
        if let tc = textColor {
            if tc == NsoPalette.onlineGreen { return .tahoma7bGreen }
            if tc == .cyan { return .tahoma7bBlue }
            if tc == .orange || tc == NsoPalette.yellowInput || tc == NsoPalette.goldTitle { return .tahoma7bYellow }
            if tc != .white && tc != NsoPalette.creamText { return .tahoma7bRed }
        }
        return selected ? .tahoma7bYellow : .tahoma7bWhite
    }

    var body: some View {
        Button(action: action) {
            NsoPixelText(
                text: title.replacingOccurrences(of: "·", with: "-"),
                font: pixelFont,
                outline: .tahoma7Black,
                scale: max(0.92, fontSize / 10.0),
                fallbackColor: textColor ?? (selected ? NsoPalette.yellowInput : .white)
            )
            .padding(.horizontal, 10)
            .frame(maxWidth: expand ? .infinity : nil)
            .frame(height: height)
            .background(NsoCloudBg(selected: selected))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Authentic `Class_em` Stacked Silver-Cornered Wood Menu Plate Button (`real_1_menu.png` 1:1!)

struct NsoMenuPlateButton: View {
    let title: String
    var highlighted: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            NsoWoodPanel(fillColor: highlighted ? NsoPalette.dwBtnFocus : NsoPalette.dwBtnFill, contentPadding: 7) {
                NsoPixelText(
                    text: title.replacingOccurrences(of: "·", with: "-"),
                    font: highlighted ? .tahoma7bYellow : .tahoma7bWhite,
                    outline: .tahoma7Black,
                    scale: 1.25,
                    fallbackColor: highlighted ? NsoPalette.yellowInput : .white
                )
                .frame(maxWidth: .infinity)
                .frame(height: 19)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Authentic `Class_fb` / `ZModForm` Square Amber-Cloud Tile (`hd/btnlBig0.png` & `hd/btnlBig1.png` 57x57 — `audit_zmod_page_0.png` & `audit_menu_popup.png` 1:1!)

struct NsoBigCloudTile: View {
    let title: String
    var selected: Bool = false
    var size: CGFloat = 62
    let action: () -> Void

    var body: some View {
        let lines = title.split(separator: "\n").map(String.init)
        Button(action: action) {
            ZStack {
                let name = selected ? "btnlBig1" : "btnlBig0"
                if let ui = NsoAssetCache.shared.uiImage(subdir: "hd", name: name) {
                    Image(uiImage: ui)
                        .interpolation(.medium)
                        .resizable()
                        .frame(width: size, height: size)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selected ? NsoPalette.dwBtnFocus : NsoPalette.dwBtnFill)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NsoPalette.rowFocusBorder, lineWidth: 1))
                        .frame(width: size, height: size)
                }
                VStack(spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, ln in
                        NsoPixelText(
                            text: ln,
                            font: .tahoma7Yellow,
                            outline: .tahoma7Black,
                            scale: size >= 60 ? 1.05 : 0.95,
                            fallbackColor: NsoPalette.yellowInput
                        )
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Authentic ZModForm.drawSwitch Golden-Amber Capsule Toggle

struct NsoAmberSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: isOn
                                ? [Color(red: 0.43, green: 0.15, blue: 0.0), Color(red: 0.74, green: 0.38, blue: 0.03), Color(red: 0.91, green: 0.65, blue: 0.15)]
                                : [Color(red: 0.14, green: 0.04, blue: 0.01), Color(red: 0.28, green: 0.10, blue: 0.01), Color(red: 0.39, green: 0.16, blue: 0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 38, height: 20)
                    .overlay(
                        Capsule()
                            .stroke(isOn ? Color(red: 0.96, green: 0.77, blue: 0.36) : Color(red: 0.45, green: 0.25, blue: 0.10), lineWidth: 1)
                    )

                Circle()
                    .fill(
                        LinearGradient(
                            colors: isOn
                                ? [Color.white, Color(red: 1.0, green: 0.95, blue: 0.78), Color(red: 0.90, green: 0.69, blue: 0.27)]
                                : [Color(red: 0.98, green: 0.94, blue: 0.88), Color(red: 0.70, green: 0.54, blue: 0.36)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 15, height: 15)
                    .shadow(color: .black.opacity(0.45), radius: 1, x: 0, y: 1)
                    .padding(.horizontal, 2.5)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Exact `Class_dw.a` Triple-Pixel Silver-Cornered Wood Panel (`0x642200` + `#000000/#D4D4D4/#574949` + `hd/bd0.png` + `hd/bd1.png`!)

struct NsoWoodPanel<Content: View>: View {
    var titleBadge: String? = nil
    var fillColor: Color = NsoPalette.dwPanelFill
    var contentPadding: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if let badge = titleBadge {
                    NsoPixelText(
                        text: badge.replacingOccurrences(of: "·", with: "-"),
                        font: .tahoma7bYellow,
                        outline: .tahoma7Black,
                        scale: 1.2,
                        fallbackColor: NsoPalette.goldTitle
                    )
                    .padding(.horizontal, 18)
                    .padding(.vertical, 4)
                    .background(NsoPalette.dwBtnFill)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(NsoPalette.badgeBorder, lineWidth: 1))
                    .cornerRadius(5)
                    .padding(.top, 9)
                    .padding(.bottom, 4)
                }
                content()
                    .padding(.horizontal, contentPadding)
                    .padding(.top, titleBadge == nil ? contentPadding : 4)
                    .padding(.bottom, contentPadding)
            }
            .frame(maxWidth: .infinity)
            .background(fillColor)
            // Exact Class_dw.java:107-112 crisp triple pixel border: Black outer -> 0xD4D4D4 silver -> 0x574949 inner!
            .overlay(
                Rectangle()
                    .stroke(Color.black, lineWidth: 1)
                    .overlay(
                        Rectangle()
                            .inset(by: 1)
                            .stroke(NsoPalette.dwSilverRim, lineWidth: 1)
                    )
                    .overlay(
                        Rectangle()
                            .inset(by: 2)
                            .stroke(NsoPalette.dwInnerRim, lineWidth: 1)
                    )
            )

            // Exact Official iOS `Paint.cs:489-494` (`ninja1.jpg` & `ninja2.jpg`):
            // 4× HD Silver Greek-Key Corners (`hd/bd0.png` 80x80 -> 20x20pt) + Top Center Silver Lotus Knot (`hd/bd2.png` 140x44 -> 35x11pt)!
            GeometryReader { geo in
                let bd0 = NsoAssetCache.shared.uiImage(subdir: "hd", name: "bd0")
                let bd2 = NsoAssetCache.shared.uiImage(subdir: "hd", name: "bd2")
                if let c = bd0 {
                    let cs: CGFloat = c.size.width >= 60 ? 20 : 16
                    Image(uiImage: c).interpolation(.medium).resizable()
                        .frame(width: cs, height: cs)
                        .position(x: cs * 0.5 - 1, y: cs * 0.5 - 1)
                    Image(uiImage: c).interpolation(.medium).resizable()
                        .frame(width: cs, height: cs)
                        .scaleEffect(x: -1, y: 1)
                        .position(x: geo.size.width - cs * 0.5 + 1, y: cs * 0.5 - 1)
                    Image(uiImage: c).interpolation(.medium).resizable()
                        .frame(width: cs, height: cs)
                        .scaleEffect(x: 1, y: -1)
                        .position(x: cs * 0.5 - 1, y: geo.size.height - cs * 0.5 + 1)
                    Image(uiImage: c).interpolation(.medium).resizable()
                        .frame(width: cs, height: cs)
                        .scaleEffect(x: -1, y: -1)
                        .position(x: geo.size.width - cs * 0.5 + 1, y: geo.size.height - cs * 0.5 + 1)
                }
                if let crown = bd2 {
                    Image(uiImage: crown).interpolation(.medium).resizable()
                        .frame(width: 42, height: 13)
                        .position(x: geo.size.width * 0.5, y: 1.5)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Authentic ZModForm Section Header & Entry Row

struct NsoSectionHeader: View {
    let title: String

    var body: some View {
        HStack {
            NsoPixelText(
                text: title.uppercased().replacingOccurrences(of: "·", with: "-"),
                font: .tahoma7bYellow,
                outline: .tahoma7Black,
                scale: 1.08,
                fallbackColor: NsoPalette.goldTitle
            )
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(NsoPalette.sectionFill)
        .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
    }
}

struct NsoEntryRow<Content: View>: View {
    var highlighted: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            content()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? NsoPalette.rowFocusFill : NsoPalette.rowFill)
        .overlay(
            Rectangle()
                .stroke(highlighted ? NsoPalette.rowFocusBorder : NsoPalette.rowBorder, lineWidth: 1)
        )
    }
}

// MARK: - Exact `Class_dw.a(g, focused, ...)` Authentic `hd/tf.png` (`29x162`, 6 slices of `29x27`) Input Box (`real_2_login.png` 1:1!)

struct NsoTfBoxBackground: View {
    var focused: Bool = false

    var body: some View {
        GeometryReader { geo in
            let baseY: CGFloat = focused ? 81 : 0
            let leftIm = NsoAssetCache.shared.cropUIImage(subdir: "hd", sheet: "tf", rect: CGRect(x: 0, y: baseY, width: 29, height: 27), cacheKey: "tf_l_\(focused)")
            let midIm  = NsoAssetCache.shared.cropUIImage(subdir: "hd", sheet: "tf", rect: CGRect(x: 0, y: baseY + 27, width: 29, height: 27), cacheKey: "tf_m_\(focused)")
            let rightIm = NsoAssetCache.shared.cropUIImage(subdir: "hd", sheet: "tf", rect: CGRect(x: 0, y: baseY + 54, width: 29, height: 27), cacheKey: "tf_r_\(focused)")

            if let l = leftIm, let m = midIm, let r = rightIm {
                let capW: CGFloat = min(22, geo.size.width * 0.25)
                HStack(spacing: 0) {
                    Image(uiImage: l).interpolation(.medium).resizable().frame(width: capW, height: geo.size.height)
                    Image(uiImage: m).interpolation(.medium).resizable().frame(maxWidth: .infinity, maxHeight: geo.size.height)
                    Image(uiImage: r).interpolation(.medium).resizable().frame(width: capW, height: geo.size.height)
                }
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(NsoPalette.inputWell)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(NsoPalette.inputBorder, lineWidth: 1))
            }
        }
    }
}

struct NsoRecessedInput: View {
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var focused: Bool = false

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(NsoPalette.mutedCream.opacity(0.65))
                    .padding(.horizontal, 12)
            }
            TextField("", text: $text)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundColor(NsoPalette.yellowInput)
                .keyboardType(keyboard)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .frame(minHeight: 34)
        .background(NsoTfBoxBackground(focused: focused || !text.isEmpty))
    }
}

struct NsoRecessedSecureInput: View {
    let placeholder: String
    @Binding var text: String
    var focused: Bool = false

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(NsoPalette.mutedCream.opacity(0.65))
                    .padding(.horizontal, 12)
            }
            SecureField("", text: $text)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundColor(NsoPalette.yellowInput)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .frame(minHeight: 34)
        .background(NsoTfBoxBackground(focused: focused || !text.isEmpty))
    }
}

// MARK: - Official 4x Retina iOS Ninja School Online Logo (`hd/tt.png` 432x248 — exact `ninja1.jpg`!)

struct NsoLogoHeader: View {
    var scale: CGFloat = 1.0
    var subtitle: String? = nil

    var body: some View {
        VStack(spacing: 3) {
            if let logo = NsoAssetCache.shared.uiImage(subdir: "hd", name: "tt")
                ?? NsoAssetCache.shared.uiImage(subdir: "", name: "tt") {
                Image(uiImage: logo)
                    .interpolation(.medium)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 118 * scale, height: 68 * scale)
            } else {
                NsoOutlinedLabel(text: "NINJA SCHOOL ONLINE", size: 18, color: NsoPalette.goldTitle)
            }
            if let sub = subtitle {
                NsoOutlinedLabel(text: sub, size: 11, color: NsoPalette.yellowInput)
            }
        }
    }
}

// MARK: - Official 4x iOS Checkbox (`hd/check.png` 56x112 — exact `ninja1.jpg` yellow checkmark!)

struct NsoIosCheckBox: View {
    let label: String
    @Binding var isChecked: Bool

    var body: some View {
        Button {
            isChecked.toggle()
        } label: {
            HStack(spacing: 7) {
                let fy: CGFloat = isChecked ? 56 : 0
                if let ui = NsoAssetCache.shared.cropUIImage(subdir: "hd", sheet: "check", rect: CGRect(x: 0, y: fy, width: 56, height: 56), cacheKey: "chk_\(isChecked)") {
                    Image(uiImage: ui)
                        .interpolation(.medium)
                        .resizable()
                        .frame(width: 18, height: 18)
                } else {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(NsoPalette.goldTitle, lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                        .overlay(isChecked ? Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundColor(NsoPalette.yellowInput) : nil)
                }
                NsoOutlinedLabel(text: label, size: 12.5, color: NsoPalette.yellowInput)
            }
        }
        .buttonStyle(.plain)
    }
}
