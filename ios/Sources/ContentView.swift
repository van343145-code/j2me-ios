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
            // Exact `real_1_menu.png` Live Animated Làng Kojin Sky + Sun + Clouds + Mountains + Village + Rolling Hills!
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 10.0, dimOpacity: activePanel == nil ? 0.0 : 0.16)

            if activePanel == nil {
                // MARK: - Exact 1:1 `real_1_menu.png` (`Class_em`) Main Menu
                VStack(spacing: 0) {
                    // Exact `Class_em.java:347` Top Status Overlay (`(Lite)` + `[Vạn Trần Idol]` + `Ip Server:`)
                    ZStack(alignment: .top) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                NsoPixelText(
                                    text: "(Lite) NSOVTIDOL v1.6.0",
                                    font: .tahoma7White,
                                    outline: .tahoma7Black,
                                    scale: 1.05
                                )
                                NsoPixelText(
                                    text: "Ip Server: \(serverIp) (Online: \(onlineCount)/\(totalCount))",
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

                    Spacer(minLength: 10)

                    // Official Ninja School Online Logo (`tt.png` 108x62) sitting directly over drifting white clouds!
                    NsoLogoHeader(scale: 1.35)
                        .padding(.bottom, 10)

                    // Exact `real_1_menu.png` 5 Tightly-Stacked `#3C1400` Silver-Cornered Mahogany Plates (`Class_em`)!
                    VStack(spacing: 4) {
                        if let firstAcc = accounts.first {
                            NsoMenuPlateButton(
                                title: "Chơi tiếp: \(firstAcc.char.isEmpty ? firstAcc.user : firstAcc.char)",
                                highlighted: true
                            ) {
                                if !firstAcc.isRunning {
                                    bridge.startAccount(firstAcc.id)
                                }
                                bridge.openViewer(accountId: firstAcc.id)
                            }
                            NsoMenuPlateButton(title: "Danh sách Nick (\(onlineCount)/\(totalCount))", highlighted: false) {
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

                        NsoMenuPlateButton(title: "Vào Map Gốc (161 Map)", highlighted: false) {
                            bridge.openOfflineMapViewer(mapId: 10)
                        }

                        NsoMenuPlateButton(title: "VTninjaPro (Auto Setup)", highlighted: false) {
                            activePanel = 1
                        }

                        NsoMenuPlateButton(title: "Máy Chủ: \(serverLabel) - Proxy", highlighted: false) {
                            activePanel = 3
                        }
                    }
                    .frame(maxWidth: 256)
                    .padding(.horizontal, 16)

                    Spacer(minLength: 16)

                    // Exact `real_1_menu.png` Bottom Corners Cloud Buttons (`hd/btnl.png`)
                    HStack {
                        NsoCloudButton(title: "OLED 0FPS", selected: false, fontSize: 11, height: 28) {
                            isSleepOLED = true
                        }
                        Spacer()
                        NsoCloudButton(title: "Đền Orochi [58]", selected: false, fontSize: 11, height: 28) {
                            bridge.openOfflineMapViewer(mapId: 58)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            } else {
                // MARK: - Exact 1:1 `audit_zmod_page_0.png` / `audit_zmod_page_1.png` `ZModForm` Silver-Cornered Wood Panel
                VStack(spacing: 0) {
                    NsoWoodPanel(titleBadge: "VTninjaPro - QLTK", contentPadding: 8) {
                        VStack(spacing: 6) {
                            // Exact `ZModForm` Cloud Tab Row (`hd/btnl.png` & `hd/btnlf.png`)
                            HStack(spacing: 4) {
                                NsoCloudButton(title: "Tài khoản", selected: activePanel == 0, fontSize: 10.5, height: 26, expand: true) {
                                    activePanel = 0
                                }
                                NsoCloudButton(title: "Auto Setup", selected: activePanel == 1, fontSize: 10.5, height: 26, expand: true) {
                                    activePanel = 1
                                }
                                NsoCloudButton(title: "Proxy", selected: activePanel == 2, fontSize: 10.5, height: 26, expand: true) {
                                    activePanel = 2
                                }
                                NsoCloudButton(title: "Server", selected: activePanel == 3, fontSize: 10.5, height: 26, expand: true) {
                                    activePanel = 3
                                }
                            }
                            .padding(.top, 2)

                            // Exact `ZModForm.java:2141` Inner `#481E04` Bordered Content Well
                            ZStack {
                                if activePanel == 0 {
                                    AccountsScreen(bridge: bridge, onToast: flashToast)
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

                            // Exact `ZModForm.java:2160` 2-Button Cloud Footer (`161 Map` | `Đóng`)
                            HStack(spacing: 6) {
                                NsoCloudButton(title: "Xem 161 Map Gốc", selected: true, fontSize: 11, height: 28, expand: true) {
                                    bridge.openOfflineMapViewer(mapId: 10)
                                }
                                NsoCloudButton(title: "Đóng", selected: false, fontSize: 11, height: 28, expand: true) {
                                    activePanel = nil
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
            }

            // OLED Black Sleep Screen (0 FPS GPU while background Rust sessions keep running!)
            if isSleepOLED {
                Color.black
                    .ignoresSafeArea()
                    .overlay(
                        VStack(spacing: 12) {
                            Circle().fill(Color.green).frame(width: 12, height: 12)
                            NsoPixelText(text: "Chế độ treo nền tối OLED - 0 FPS", font: .tahoma7bYellow, outline: .tahoma7Black, scale: 1.25)
                            if let s = bridge.hostState {
                                NsoPixelText(text: "Đang chạy: \(s.online_count)/\(s.accounts.count) tài khoản", font: .tahoma7White, outline: nil, scale: 1.15)
                            }
                            NsoPixelText(
                                text: bgKeeper.isActive ? "Audio giữ nền: ĐANG BẬT" : "Audio giữ nền: TẮT",
                                font: bgKeeper.isActive ? .tahoma7bGreen : .tahoma7bRed,
                                outline: nil,
                                scale: 1.1
                            )
                            NsoPixelText(text: "Chạm bất kỳ đâu để mở sáng", font: .tahoma7Grey, outline: nil, scale: 1.05)
                                .padding(.top, 16)
                        }
                    )
                    .onTapGesture { isSleepOLED = false }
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
