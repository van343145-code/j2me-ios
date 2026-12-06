import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var bridge = CoreBridge()
    @StateObject private var bgKeeper = BackgroundKeeper()

    /// `nil` = Exact `real_1_menu.png` (`Class_em`) Main Menu over live Kojin scenery!
    /// `0` = Tài khoản, `1` = Auto Setup (VTninjaPro), `2` = Proxy, `3` = Server & Nhật ký
    @State private var activePanel: Int? = nil
    @State private var showQuickLoginSheet = false
    @State private var isSleepOLED = false
    @State private var toastMsg: String?

    var body: some View {
        let state = bridge.hostState
        let accounts = state?.accounts ?? []
        let onlineCount = state?.online_count ?? 0
        let totalCount = accounts.count
        let firstServer = state?.servers.first
        let serverLabel = firstServer?.name ?? "Kunai"
        let serverIp = firstServer != nil ? "\(firstServer!.host):\(firstServer!.port)" : "nj4.teamobi.com:14444"

        ZStack {
            // Official 4x Retina iOS HD Animated Làng Kojin Sky + Sun + Clouds + Mountains + Rolling Hills!
            // Paused to true 0 FPS GPU whenever OLED / Headless Sleep is active!
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 10.0, dimOpacity: activePanel == nil ? 0.0 : 0.16, paused: isSleepOLED)

            if activePanel == nil {
                // MARK: - Official Ninja School iOS 4x HD Main Menu connected to QLTK & 0 FPS Headless Mode!
                VStack(spacing: 0) {
                    ZStack(alignment: .top) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                NsoPixelText(
                                    text: "NSO iOS HD - QLTK v2.1.0",
                                    font: .tahoma7White,
                                    outline: .tahoma7Black,
                                    scale: 1.05
                                )
                                NsoPixelText(
                                    text: "Server: \(serverIp) (Online: \(onlineCount)/\(totalCount))",
                                    font: .tahoma7White,
                                    outline: .tahoma7Black,
                                    scale: 0.95
                                )
                            }
                            Spacer()
                        }

                        NsoPixelText(
                            text: "[Vạn Trần Idol]",
                            font: .tahoma7bBlue,
                            outline: .tahoma7Black,
                            scale: 1.15,
                            fallbackColor: .cyan
                        )
                        .padding(.top, 1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 6)

                    // Live 0 FPS Headless Running Banner whenever accounts are active while Game UI is hidden!
                    if onlineCount > 0 && !bridge.isViewerPresented {
                        HStack(spacing: 8) {
                            Circle().fill(NsoPalette.onlineGreen).frame(width: 8, height: 8)
                            NsoOutlinedLabel(
                                text: "Đang chạy ngầm \(onlineCount) nick · UI Game: ẨN (0 FPS)",
                                size: 11,
                                color: NsoPalette.yellowInput
                            )
                            Spacer()
                            NsoCloudButton(title: "Hiện UI Game", selected: true, fontSize: 10.5, height: 24) {
                                bridge.resumeGameUi()
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(NsoPalette.dwBtnFill.opacity(0.92))
                        .overlay(Rectangle().stroke(NsoPalette.onlineGreen.opacity(0.75), lineWidth: 1))
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                    }

                    Spacer(minLength: 10)

                    // Official 4x Retina iOS Ninja School Logo (`hd/tt.png` 432x248 — exact `ninja1.jpg`!)
                    NsoLogoHeader(scale: 1.38)
                        .padding(.bottom, 10)

                    // Stacked Silver-Cornered Mahogany Menu Plates
                    VStack(spacing: 4) {
                        if let firstAcc = accounts.first(where: { $0.isRunning }) ?? accounts.first {
                            NsoMenuPlateButton(
                                title: firstAcc.isRunning
                                    ? "Hiện UI Game: \(firstAcc.char.isEmpty ? firstAcc.user : firstAcc.char)"
                                    : "Đăng nhập: \(firstAcc.char.isEmpty ? firstAcc.user : firstAcc.char)",
                                highlighted: true
                            ) {
                                if !firstAcc.isRunning {
                                    bridge.startAccount(firstAcc.id)
                                }
                                bridge.openViewer(accountId: firstAcc.id)
                            }
                            NsoMenuPlateButton(title: "Quản Lý Tài Khoản (\(onlineCount)/\(totalCount))", highlighted: false) {
                                activePanel = 0
                            }
                        } else {
                            NsoMenuPlateButton(title: "Đăng nhập / Thêm Nick", highlighted: true) {
                                showQuickLoginSheet = true
                            }
                            NsoMenuPlateButton(title: "Quản Lý Tài Khoản (QLTK)", highlighted: false) {
                                activePanel = 0
                            }
                        }

                        NsoMenuPlateButton(title: "Vào Map Gốc iOS HD (161 Map)", highlighted: false) {
                            bridge.openOfflineMapViewer(mapId: 10)
                        }

                        NsoMenuPlateButton(title: "CMD Rust Siêu Nhẹ (0 FPS)", highlighted: false) {
                            activePanel = 4
                        }

                        NsoMenuPlateButton(title: "Cấu Hình Auto (MainForm)", highlighted: false) {
                            activePanel = 1
                        }

                        NsoMenuPlateButton(title: "Máy Chủ: \(serverLabel) - Proxy", highlighted: false) {
                            activePanel = 3
                        }
                    }
                    .frame(maxWidth: 268)
                    .padding(.horizontal, 16)

                    Spacer(minLength: 16)

                    // Bottom Corners: Official 4x HD Cloud Buttons (`Ẩn UI · OLED 0 FPS` | `Đền Orochi [58]`)
                    HStack {
                        NsoCloudButton(title: "Tắt UI · 0 FPS", selected: false, fontSize: 11, height: 29) {
                            isSleepOLED = true
                            bridge.setOledLowPower(true)
                        }
                        Spacer()
                        NsoCloudButton(title: "Đền Orochi [58]", selected: false, fontSize: 11, height: 29) {
                            bridge.openOfflineMapViewer(mapId: 58)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            } else {
                // MARK: - QLTK MainForm Panel (Accounts + Auto + Proxy + Server + 0 FPS Headless Controls)
                VStack(spacing: 0) {
                    NsoWoodPanel(titleBadge: "NSO iOS HD - QLTK", contentPadding: 8) {
                        VStack(spacing: 6) {
                            HStack(spacing: 4) {
                                NsoCloudButton(title: "TK", selected: activePanel == 0, fontSize: 10, height: 26, expand: true) {
                                    activePanel = 0
                                }
                                NsoCloudButton(title: "CMD", selected: activePanel == 4, fontSize: 10, height: 26, expand: true) {
                                    activePanel = 4
                                }
                                NsoCloudButton(title: "Auto", selected: activePanel == 1, fontSize: 10, height: 26, expand: true) {
                                    activePanel = 1
                                }
                                NsoCloudButton(title: "Proxy", selected: activePanel == 2, fontSize: 10, height: 26, expand: true) {
                                    activePanel = 2
                                }
                                NsoCloudButton(title: "Server", selected: activePanel == 3, fontSize: 10, height: 26, expand: true) {
                                    activePanel = 3
                                }
                            }
                            .padding(.top, 2)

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
                            .background(Color(red: 0x48 / 255.0, green: 0x1E / 255.0, blue: 0x04 / 255.0))
                            .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))

                            // Footer: `Hiện UI Game` / `Tắt UI 0 FPS` / `Đóng`
                            HStack(spacing: 6) {
                                NsoCloudButton(
                                    title: onlineCount > 0 ? "Hiện UI Game" : "Xem 161 Map HD",
                                    selected: true,
                                    fontSize: 11,
                                    height: 28,
                                    expand: true
                                ) {
                                    if onlineCount > 0 {
                                        bridge.resumeGameUi()
                                    } else {
                                        bridge.openOfflineMapViewer(mapId: 10)
                                    }
                                }
                                NsoCloudButton(title: "Tắt UI 0FPS", selected: false, fontSize: 11, height: 28) {
                                    isSleepOLED = true
                                    bridge.setOledLowPower(true)
                                }
                                NsoCloudButton(title: "Đóng", selected: false, fontSize: 11, height: 28) {
                                    activePanel = nil
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
            }

            // OLED Black Headless Screen (TRUE 0 FPS GPU & 0 Hz Game Viewer while ALL Rust TCP sessions keep running!)
            if isSleepOLED {
                Color.black
                    .ignoresSafeArea()
                    .overlay(
                        VStack(spacing: 14) {
                            Circle().fill(NsoPalette.onlineGreen).frame(width: 12, height: 12)
                            NsoOutlinedLabel(text: "ĐÃ TẮT / ẨN UI XEM GAME · 0 FPS GPU", size: 14, color: NsoPalette.yellowInput)
                            if let s = bridge.hostState {
                                NsoOutlinedLabel(
                                    text: "Đang hoạt động ngầm: \(s.online_count)/\(s.accounts.count) tài khoản",
                                    size: 13,
                                    color: .white
                                )
                            }
                            NsoOutlinedLabel(
                                text: bgKeeper.isActive ? "Giữ kết nối nền iOS: ĐANG BẬT" : "Giữ kết nối nền iOS: TẮT",
                                size: 12,
                                color: bgKeeper.isActive ? NsoPalette.onlineGreen : .red
                            )
                            HStack(spacing: 10) {
                                NsoCloudButton(title: "Mở QLTK", selected: false, fontSize: 12, height: 31) {
                                    isSleepOLED = false
                                    bridge.setOledLowPower(false)
                                }
                                NsoCloudButton(title: "Hiện UI Xem Game", selected: true, fontSize: 12, height: 31) {
                                    isSleepOLED = false
                                    bridge.setOledLowPower(false)
                                    bridge.resumeGameUi()
                                }
                            }
                            .padding(.top, 8)
                        }
                        .padding(20)
                    )
            }

            // Authentic Cloud Toast Banner
            if let msg = toastMsg {
                VStack {
                    NsoPixelText(
                        text: msg.replacingOccurrences(of: "·", with: "-"),
                        font: .tahoma7bYellow,
                        outline: .tahoma7Black,
                        scale: 1.15,
                        fallbackColor: NsoPalette.yellowInput
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(NsoCloudBg(selected: true))
                    .padding(.top, 46)
                    .padding(.horizontal, 16)
                    Spacer()
                }
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQuickLoginSheet) {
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
            GameViewScreen(bridge: bridge)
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
