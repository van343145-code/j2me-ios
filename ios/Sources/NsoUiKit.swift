import SwiftUI
import UIKit

// MARK: - Exact NSOVTIDOL / ZModForm.java Palette & Pixel-Art Sprite Helpers

enum NsoPalette {
    // Exact hex colors extracted from ZModForm.java & Class_dw.java & Class_ff.java
    static let screenBg       = Color(red: 0.08, green: 0.04, blue: 0.01) // #140A03
    static let panelWood      = Color(red: 0.42, green: 0.18, blue: 0.04) // #6B2D0B (Class_dw wood body)
    static let panelWoodInner = Color(red: 0.36, green: 0.15, blue: 0.03) // #5B2608
    static let sectionFill    = Color(red: 0.235, green: 0.078, blue: 0.0) // #3C1400 (ZModForm e.info)
    static let sectionBorder  = Color(red: 0.612, green: 0.447, blue: 0.251) // #9C7240
    static let rowFill        = Color(red: 0.329, green: 0.129, blue: 0.016) // #542104 (ZModForm entry)
    static let rowFocusFill   = Color(red: 0.471, green: 0.235, blue: 0.071) // #783C12
    static let rowBorder      = Color(red: 0.549, green: 0.361, blue: 0.180) // #8C5C2E
    static let rowFocusBorder = Color(red: 1.000, green: 0.812, blue: 0.314) // #FFCF50
    static let inputWell      = Color(red: 0.215, green: 0.095, blue: 0.035) // #371809 (Class_ff recessed field)
    static let inputBorder    = Color(red: 0.340, green: 0.180, blue: 0.090)
    static let yellowInput    = Color(red: 1.000, green: 0.910, blue: 0.260) // #FFE842 (Class_ff yellow text)
    static let goldTitle      = Color(red: 1.000, green: 0.780, blue: 0.180) // #FFC72E (VTninjaPro header)
    static let creamText      = Color(red: 0.980, green: 0.940, blue: 0.840)
    static let mutedCream     = Color(red: 0.820, green: 0.720, blue: 0.560)
    static let stoneLight     = Color(red: 0.740, green: 0.740, blue: 0.740) // Silver stone border
    static let stoneDark      = Color(red: 0.320, green: 0.320, blue: 0.320)
    static let badgeWood      = Color(red: 0.250, green: 0.100, blue: 0.020)
    static let badgeBorder    = Color(red: 0.840, green: 0.660, blue: 0.380)
    static let onlineGreen    = Color(red: 0.320, green: 0.920, blue: 0.360)
}

// MARK: - Orientation Switcher (1-tap Landscape 420x320 <-> Portrait!)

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

// MARK: - Outlined Crisp Text (matching Class_gx.i / Class_gx.j black outline)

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

// MARK: - Authentic 9-Slice Cloud Button (`hd/btnl.png` & `hd/btnlf.png` with BTN_CAP=11, capY=6)

struct NsoCloudBg: View {
    var selected: Bool = false

    var body: some View {
        let name = selected ? "btnlf" : "btnl"
        if let raw = NsoAssetCache.shared.uiImage(subdir: "hd", name: name) {
            let sliced = raw.resizableImage(
                withCapInsets: UIEdgeInsets(top: 6, left: 11, bottom: 6, right: 11),
                resizingMode: .stretch
            )
            Image(uiImage: sliced)
                .interpolation(.none)
                .resizable()
        } else {
            RoundedRectangle(cornerRadius: 5)
                .fill(selected ? Color(red: 0.53, green: 0.38, blue: 0.09) : Color(red: 0.38, green: 0.15, blue: 0.0))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(selected ? NsoPalette.rowFocusBorder : NsoPalette.sectionBorder, lineWidth: 1)
                )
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

    var body: some View {
        Button(action: action) {
            NsoOutlinedLabel(
                text: title,
                size: fontSize,
                color: textColor ?? (selected ? NsoPalette.yellowInput : .white)
            )
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .frame(maxWidth: expand ? .infinity : nil)
            .frame(height: height)
            .background(NsoCloudBg(selected: selected))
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

// MARK: - Authentic Class_dw.java Silver-Cornered Wood Panel (`hd/bd0.png` 4 corners + `hd/bd1.png` crown!)

struct NsoWoodPanel<Content: View>: View {
    var titleBadge: String? = nil
    var contentPadding: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if let badge = titleBadge {
                    Text(badge)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(NsoPalette.goldTitle)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 3)
                        .background(NsoPalette.badgeWood)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(NsoPalette.badgeBorder, lineWidth: 1)
                        )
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
            .background(NsoPalette.panelWood)
            .overlay(
                Rectangle()
                    .strokeBorder(NsoPalette.stoneDark, lineWidth: 3)
                    .overlay(
                        Rectangle()
                            .inset(by: 1.5)
                            .stroke(NsoPalette.stoneLight, lineWidth: 1.2)
                    )
            )

            // 4 Silver-Stone Corners (`hd/bd0.png` 24x13) + Top Center Crown (`hd/bd1.png` 56x8)
            GeometryReader { geo in
                let bd0 = NsoAssetCache.shared.uiImage(subdir: "hd", name: "bd0")
                let bd1 = NsoAssetCache.shared.uiImage(subdir: "hd", name: "bd1")
                if let c = bd0 {
                    // Top-Left
                    Image(uiImage: c).interpolation(.none).resizable()
                        .frame(width: 24, height: 13)
                        .position(x: 11, y: 5.5)
                    // Top-Right (flip X)
                    Image(uiImage: c).interpolation(.none).resizable()
                        .frame(width: 24, height: 13)
                        .scaleEffect(x: -1, y: 1)
                        .position(x: geo.size.width - 11, y: 5.5)
                    // Bottom-Left (flip Y)
                    Image(uiImage: c).interpolation(.none).resizable()
                        .frame(width: 24, height: 13)
                        .scaleEffect(x: 1, y: -1)
                        .position(x: 11, y: geo.size.height - 5.5)
                    // Bottom-Right (flip X & Y)
                    Image(uiImage: c).interpolation(.none).resizable()
                        .frame(width: 24, height: 13)
                        .scaleEffect(x: -1, y: -1)
                        .position(x: geo.size.width - 11, y: geo.size.height - 5.5)
                }
                if let crown = bd1 {
                    Image(uiImage: crown).interpolation(.none).resizable()
                        .frame(width: 56, height: 8)
                        .position(x: geo.size.width * 0.5, y: 2.5)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Authentic ZModForm Section Header & Row Containers

struct NsoSectionHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(NsoPalette.goldTitle)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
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

// MARK: - Authentic Class_ff Recessed Input Fields (Dark Wood Well + Yellow Text)

struct NsoRecessedInput: View {
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(NsoPalette.mutedCream.opacity(0.6))
                    .padding(.horizontal, 10)
            }
            TextField("", text: $text)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(NsoPalette.yellowInput)
                .keyboardType(keyboard)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .background(NsoPalette.inputWell)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(NsoPalette.inputBorder, lineWidth: 1.2)
        )
        .cornerRadius(4)
    }
}

struct NsoRecessedSecureInput: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(NsoPalette.mutedCream.opacity(0.6))
                    .padding(.horizontal, 10)
            }
            SecureField("", text: $text)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(NsoPalette.yellowInput)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .background(NsoPalette.inputWell)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(NsoPalette.inputBorder, lineWidth: 1.2)
        )
        .cornerRadius(4)
    }
}

// MARK: - Official Ninja School Online Pixel Logo Header (`u/nso_logo.png`)

struct NsoLogoHeader: View {
    var scale: CGFloat = 1.0
    var subtitle: String? = nil

    var body: some View {
        VStack(spacing: 3) {
            if let logo = NsoAssetCache.shared.uiImage(subdir: "u", name: "nso_logo") {
                Image(uiImage: logo)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 121 * scale, height: 68 * scale)
            } else {
                NsoOutlinedLabel(text: "NINJA SCHOOL ONLINE", size: 18, color: NsoPalette.goldTitle)
            }
            if let sub = subtitle {
                NsoOutlinedLabel(text: sub, size: 11, color: NsoPalette.yellowInput)
            }
        }
    }
}
