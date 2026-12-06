import SwiftUI
import UIKit

/// Portrait-First Split-Screen QLTK + 100% Pure-Rust Original TeaMobi iOS 4x Retina HD Viewport!
/// - Top: Live Pure-Rust CoreGraphics game canvas (`IosRustRenderRepresentable`, 0% Swift game logic)
///        collapsible to a 44pt 0-FPS GPU bar OR expandable to Fullscreen!
/// - Bottom: Multi-account QLTK + Ultra-light Rust CMD + Full 15-Module NSOVTIDOL Auto Setup + Proxy + Server!
struct ContentView: View {
    @StateObject private var bridge = CoreBridge()
    @StateObject private var bgKeeper = BackgroundKeeper()

    /// 0 = Tài khoản QLTK, 4 = CMD Rust, 1 = Auto Setup (15 modules), 2 = Proxy, 3 = Server & Log
    @State private var activePanel: Int = 0
    @State private var showQuickAddSheet = false
    @State private var isUiHidden0Fps = false
    @State private var isExpandedViewport = false
    @State private var isSleepOLED = false
    @State private var toastMsg: String?

    var body: some View {
        let state = bridge.hostState
        let accounts = state?.accounts ?? []
        let onlineCount = state?.online_count ?? 0
        let totalCount = accounts.count
        let viewedAcc = accounts.first(where: { $0.id == state?.viewed_id })
            ?? accounts.first(where: { $0.isRunning })

        ZStack {
            Color(red: 0.043, green: 0.055, blue: 0.078)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // MARK: 1. Compact Portrait Header Bar
                HStack(spacing: 6) {
                    Circle()
                        .fill(onlineCount > 0 ? NsoPalette.onlineGreen : Color.gray)
                        .frame(width: 8, height: 8)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("NSO iOS Gốc (Rust) · QLTK v3.1")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(NsoPalette.yellowInput)
                            .lineLimit(1)
                        Text(viewedAcc != nil
                             ? "\(viewedAcc!.char.isEmpty ? viewedAcc!.user : viewedAcc!.char) · \(viewedAcc!.server_name) · \(viewedAcc!.phase) · \(isUiHidden0Fps ? "0 FPS" : "30 FPS")"
                             : "iOS Gốc 100% Rust · Online \(onlineCount)/\(totalCount) · \(isUiHidden0Fps ? "0 FPS" : "30 FPS")")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(Color(red: 0.62, green: 0.70, blue: 0.80))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    NsoCloudButton(
                        title: isUiHidden0Fps ? "▶ Xem Game" : "Ẩn UI 0 FPS",
                        selected: isUiHidden0Fps,
                        textColor: isUiHidden0Fps ? NsoPalette.onlineGreen : NsoPalette.yellowInput,
                        fontSize: 10.5,
                        height: 26
                    ) {
                        isUiHidden0Fps.toggle()
                        bridge.isHeadlessUiHidden = isUiHidden0Fps
                        flashToast(isUiHidden0Fps ? "Đã ẩn UI -> 0 FPS GPU (Đăng nhập / Auto / ReLogin vẫn chạy 100%)" : "Đã hiện lại UI iOS Gốc Rust (30 FPS)")
                    }

                    NsoCloudButton(
                        title: isExpandedViewport ? "Thu gọn" : "Toàn màn",
                        selected: false,
                        fontSize: 10.5,
                        height: 26
                    ) {
                        if isUiHidden0Fps { isUiHidden0Fps = false }
                        isExpandedViewport.toggle()
                    }

                    NsoCloudButton(title: "+ Acc", selected: true, fontSize: 10.5, height: 26) {
                        showQuickAddSheet = true
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(red: 0.075, green: 0.095, blue: 0.135))
                .overlay(Rectangle().frame(height: 1).foregroundColor(NsoPalette.sectionBorder), alignment: .bottom)

                // MARK: 2. Pure-Rust Original TeaMobi iOS 4x HD Viewport (or 44pt 0-FPS OLED Banner)
                if isUiHidden0Fps || isSleepOLED {
                    HStack(spacing: 8) {
                        Circle().fill(NsoPalette.onlineGreen).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("ĐÃ ẨN UI XEM GAME · RENDER GPU = 0 FPS")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundColor(NsoPalette.onlineGreen)
                            Text("Lõi Rust + Auto + ReLogin + Silent Audio vẫn chạy ngầm (\(onlineCount)/\(totalCount) nick)")
                                .font(.system(size: 9.5))
                                .foregroundColor(Color(red: 0.72, green: 0.80, blue: 0.88))
                                .lineLimit(1)
                        }
                        Spacer()
                        NsoCloudButton(title: "OLED Đen", selected: false, fontSize: 10, height: 24) {
                            isSleepOLED = true
                            bridge.setOledLowPower(true)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.black)
                    .overlay(Rectangle().frame(height: 1).foregroundColor(NsoPalette.onlineGreen.opacity(0.6)), alignment: .bottom)
                } else {
                    ZStack(alignment: .top) {
                        Color.black
                        IosRustRenderRepresentable(
                            isPaused0Fps: isUiHidden0Fps || isSleepOLED || bridge.isViewerPresented,
                            cacheRoot: bridge.cacheRoot
                        )
                        .aspectRatio(420.0 / 262.0, contentMode: .fit)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: isExpandedViewport ? UIScreen.main.bounds.height * 0.62 : min(UIScreen.main.bounds.width * 262.0 / 420.0, UIScreen.main.bounds.height * 0.38))
                    .clipped()
                    .overlay(Rectangle().frame(height: 1).foregroundColor(NsoPalette.sectionBorder), alignment: .bottom)
                }

                // MARK: 3. Live Telemetry Bar (always live at 0 FPS & 30 FPS!)
                if let acc = viewedAcc {
                    HStack(spacing: 6) {
                        Text(acc.phase == "IN_GAME"
                             ? "● \(acc.char.isEmpty ? acc.user : acc.char) Lv.\(acc.lv) · HP \(acc.hp)/\(acc.max_hp) · MP \(acc.mp)/\(acc.max_mp) · \(acc.map_name) [\(acc.map_id)] K\(acc.zone)"
                             : "○ \(acc.user) [\(acc.phase)] · \(acc.status)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(acc.phase == "IN_GAME" ? NsoPalette.yellowInput : Color(red: 0.78, green: 0.84, blue: 0.92))
                            .lineLimit(1)
                        Spacer()
                        Text(acc.auto ? "AUTO ON" : "TAY")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(acc.auto ? NsoPalette.onlineGreen : .gray)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(red: 0.06, green: 0.08, blue: 0.11))
                    .overlay(Rectangle().frame(height: 0.8).foregroundColor(NsoPalette.sectionBorder.opacity(0.6)), alignment: .bottom)
                }

                // MARK: 4. Portrait Bottom QLTK + Rust CMD + 15-Module Auto Workspace
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        NsoCloudButton(title: "TK (\(totalCount))", selected: activePanel == 0, fontSize: 10, height: 26, expand: true) {
                            activePanel = 0
                        }
                        NsoCloudButton(title: "CMD Rust", selected: activePanel == 4, fontSize: 10, height: 26, expand: true) {
                            activePanel = 4
                        }
                        NsoCloudButton(title: "Auto (15)", selected: activePanel == 1, fontSize: 10, height: 26, expand: true) {
                            activePanel = 1
                        }
                        NsoCloudButton(title: "Proxy", selected: activePanel == 2, fontSize: 10, height: 26, expand: true) {
                            activePanel = 2
                        }
                        NsoCloudButton(title: "Server", selected: activePanel == 3, fontSize: 10, height: 26, expand: true) {
                            activePanel = 3
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 5)

                    ZStack {
                        if activePanel == 0 {
                            AccountsScreen(bridge: bridge, onToast: flashToast)
                        } else if activePanel == 4 {
                            CmdScreen(bridge: bridge, isSleepOLED: $isSleepOLED, onToast: flashToast)
                        } else if activePanel == 1 {
                            GlobalConfigScreen(bridge: bridge, onToast: flashToast)
                        } else if activePanel == 2 {
                            ProxyScreen(bridge: bridge, onToast: flashToast)
                        } else {
                            SettingsScreen(bridge: bridge, bgKeeper: bgKeeper, isSleepOLED: $isSleepOLED, onToast: flashToast)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 0x24 / 255.0, green: 0x12 / 255.0, blue: 0x06 / 255.0))
                    .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
            }

            // MARK: Pitch-Black OLED 0 FPS Overnight Overlay
            if isSleepOLED {
                Color.black
                    .ignoresSafeArea()
                    .overlay(
                        VStack(spacing: 14) {
                            Circle().fill(NsoPalette.onlineGreen).frame(width: 12, height: 12)
                            NsoOutlinedLabel(text: "CHẾ ĐỘ TREO ĐÊM OLED · 0 FPS GPU", size: 14, color: NsoPalette.yellowInput)
                            NsoOutlinedLabel(
                                text: "Đang chạy ngầm 100% Rust Core: \(onlineCount)/\(totalCount) tài khoản",
                                size: 12.5,
                                color: .white
                            )
                            NsoOutlinedLabel(
                                text: bgKeeper.isActive ? "Giữ mạng nền iOS (Audio): ĐANG BẬT" : "Giữ mạng nền iOS: TẮT",
                                size: 11.5,
                                color: bgKeeper.isActive ? NsoPalette.onlineGreen : .red
                            )
                            HStack(spacing: 10) {
                                NsoCloudButton(title: "Mở QLTK (0 FPS)", selected: false, fontSize: 12, height: 31) {
                                    isSleepOLED = false
                                    isUiHidden0Fps = true
                                    bridge.setOledLowPower(false)
                                }
                                NsoCloudButton(title: "Hiện lại Game 30 FPS", selected: true, fontSize: 12, height: 31) {
                                    isSleepOLED = false
                                    isUiHidden0Fps = false
                                    bridge.setOledLowPower(false)
                                }
                            }
                            .padding(.top, 8)
                        }
                        .padding(20)
                    )
            }

            // Toast Banner
            if let msg = toastMsg {
                VStack {
                    NsoPixelText(
                        text: msg.replacingOccurrences(of: "·", with: "-"),
                        font: .tahoma7bYellow,
                        outline: .tahoma7Black,
                        scale: 1.1,
                        fallbackColor: NsoPalette.yellowInput
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(NsoCloudBg(selected: true))
                    .padding(.top, 52)
                    .padding(.horizontal, 14)
                    Spacer()
                }
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQuickAddSheet) {
            AddEditNickSheet(
                bridge: bridge,
                editing: nil,
                initialTab: 0,
                onSaved: { msg in
                    flashToast(msg)
                    activePanel = 0
                }
            )
        }
        .fullScreenCover(isPresented: $bridge.isViewerPresented) {
            // Fullscreen Pure-Rust Original iOS Renderer!
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()
                IosRustRenderRepresentable(
                    isPaused0Fps: false,
                    cacheRoot: bridge.cacheRoot
                )
                .aspectRatio(420.0 / 262.0, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 8) {
                    NsoCloudButton(title: "← QLTK", selected: false, fontSize: 11, height: 26) {
                        bridge.closeFullscreenToPortrait()
                    }
                    Spacer()
                    NsoCloudButton(title: "Ẩn UI · 0 FPS", selected: true, fontSize: 11, height: 26) {
                        bridge.closeFullscreenToPortrait()
                        isUiHidden0Fps = true
                        bridge.isHeadlessUiHidden = true
                        flashToast("Đã ẩn UI -> 0 FPS GPU (Đăng nhập / Auto / ReLogin vẫn chạy 100%)")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
            }
            .preferredColorScheme(.dark)
        }
        .onChange(of: bridge.isHeadlessUiHidden) { hidden in
            if isUiHidden0Fps != hidden {
                isUiHidden0Fps = hidden
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            bgKeeper.setEnabled(true)
        }
    }

    private func flashToast(_ msg: String) {
        toastMsg = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            if toastMsg == msg { toastMsg = nil }
        }
    }
}
