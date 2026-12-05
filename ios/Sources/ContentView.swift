import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var bridge = CoreBridge()
    @StateObject private var bgKeeper = BackgroundKeeper()

    @State private var selectedTab = 0
    @State private var isSleepOLED = false
    @State private var toastMsg: String?

    var body: some View {
        let onlineCount = bridge.hostState?.online_count ?? 0
        let totalCount = bridge.hostState?.accounts.count ?? 0

        ZStack {
            // Exact `real_1_menu.png` Bright Animated Kojin Sky + Sun + Clouds + Mountains + Village + Rolling Green Hills!
            NsoScenicBackdrop(bgId: 0, scrollSpeed: 10.0, dimOpacity: 0.08)

            VStack(spacing: 6) {
                // Top Official NSO (`tt.png` 108x62) + NSOVTIDOL Compact Banner
                HStack(spacing: 8) {
                    if let logo = NsoAssetCache.shared.uiImage(subdir: "", name: "tt")
                        ?? NsoAssetCache.shared.uiImage(subdir: "u", name: "nso_logo") {
                        Image(uiImage: logo)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 66, height: 38)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        NsoOutlinedLabel(text: "[Vạn Trần Idol]", size: 13, color: NsoPalette.yellowInput)
                        NsoOutlinedLabel(
                            text: "Online: \(onlineCount)/\(totalCount) nick · v1.5.0",
                            size: 10,
                            color: onlineCount > 0 ? NsoPalette.onlineGreen : .white,
                            monospaced: true
                        )
                    }
                    Spacer(minLength: 4)
                    NsoCloudButton(
                        title: "161 Map",
                        selected: true,
                        fontSize: 10,
                        height: 25
                    ) {
                        bridge.openOfflineMapViewer(mapId: 10)
                    }
                    NsoCloudButton(
                        title: "OLED 0FPS",
                        selected: false,
                        textColor: NsoPalette.creamText,
                        fontSize: 10,
                        height: 25
                    ) {
                        isSleepOLED = true
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)

                // Authentic Silver-Cornered ZModForm Main Wood Frame (`hd/bd0.png` + `hd/bd1.png`)
                // When 0 accounts on Tab 0, show exact `real_1_menu.png` full bright Kojin sky + stacked silver-cornered plates!
                if selectedTab == 0 && totalCount == 0 {
                    VStack(spacing: 6) {
                        HStack(spacing: 5) {
                            NsoCloudButton(title: "Tài khoản", selected: selectedTab == 0, fontSize: 11, height: 27, expand: true) {
                                selectedTab = 0
                            }
                            NsoCloudButton(title: "Auto Setup", selected: selectedTab == 1, fontSize: 11, height: 27, expand: true) {
                                selectedTab = 1
                            }
                            NsoCloudButton(title: "Proxy", selected: selectedTab == 2, fontSize: 11, height: 27, expand: true) {
                                selectedTab = 2
                            }
                            NsoCloudButton(title: "Server", selected: selectedTab == 3, fontSize: 11, height: 27, expand: true) {
                                selectedTab = 3
                            }
                        }
                        .padding(.horizontal, 10)

                        AccountsScreen(bridge: bridge, onToast: flashToast)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.bottom, 4)
                } else {
                    NsoWoodPanel(titleBadge: "VTninjaPro · QLTK", contentPadding: 8) {
                        VStack(spacing: 7) {
                            // Top Cloud Tab Row (1:1 with ZModForm `Train | PK | Auto | VTninjaPro`!)
                            HStack(spacing: 5) {
                                NsoCloudButton(title: "Tài khoản", selected: selectedTab == 0, fontSize: 11, height: 27, expand: true) {
                                    selectedTab = 0
                                }
                                NsoCloudButton(title: "Auto Setup", selected: selectedTab == 1, fontSize: 11, height: 27, expand: true) {
                                    selectedTab = 1
                                }
                                NsoCloudButton(title: "Proxy", selected: selectedTab == 2, fontSize: 11, height: 27, expand: true) {
                                    selectedTab = 2
                                }
                                NsoCloudButton(title: "Server", selected: selectedTab == 3, fontSize: 11, height: 27, expand: true) {
                                    selectedTab = 3
                                }
                            }
                            .padding(.top, 2)

                            // Inner Framed Content Well
                            ZStack {
                                if selectedTab == 0 {
                                    AccountsScreen(bridge: bridge, onToast: flashToast)
                                } else if selectedTab == 1 {
                                    GlobalConfigScreen(bridge: bridge, onToast: flashToast)
                                } else if selectedTab == 2 {
                                    ProxyScreen(bridge: bridge, onToast: flashToast)
                                } else {
                                    SettingsScreen(bridge: bridge, bgKeeper: bgKeeper, isSleepOLED: $isSleepOLED, onToast: flashToast)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(NsoPalette.panelWoodInner.opacity(0.92))
                            .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                }
            }

            // OLED Black Sleep Screen (0 FPS GPU while background Rust sessions keep running!)
            if isSleepOLED {
                Color.black
                    .ignoresSafeArea()
                    .overlay(
                        VStack(spacing: 12) {
                            Circle().fill(Color.green).frame(width: 12, height: 12)
                            Text("Chế độ treo nền tối OLED · 0 FPS")
                                .font(.headline)
                                .foregroundColor(NsoPalette.yellowInput)
                            if let s = bridge.hostState {
                                Text("Đang chạy: \(s.online_count)/\(s.accounts.count) tài khoản")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.gray)
                            }
                            Text(bgKeeper.isActive ? "Audio giữ nền: ĐANG BẬT" : "Audio giữ nền: TẮT")
                                .font(.caption2)
                                .foregroundColor(bgKeeper.isActive ? Color.green : Color.orange)
                            Text("Chạm bất kỳ đâu để mở sáng")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.top, 16)
                        }
                    )
                    .onTapGesture { isSleepOLED = false }
            }

            // Authentic Cloud Toast Banner
            if let msg = toastMsg {
                VStack {
                    NsoOutlinedLabel(text: msg, size: 12, color: NsoPalette.yellowInput)
                        .multilineTextAlignment(.center)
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
