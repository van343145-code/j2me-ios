import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var bridge = CoreBridge()
    @StateObject private var bgKeeper = BackgroundKeeper()

    @State private var selectedTab = 0
    @State private var isSleepOLED = false
    @State private var toastMsg: String?

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                AccountsScreen(bridge: bridge, onToast: flashToast)
                    .tabItem {
                        Label("Tài khoản", systemImage: "person.3.fill")
                    }
                    .tag(0)

                GlobalConfigScreen(bridge: bridge, onToast: flashToast)
                    .tabItem {
                        Label("Cấu hình", systemImage: "slider.horizontal.3")
                    }
                    .tag(1)

                ProxyScreen(bridge: bridge, onToast: flashToast)
                    .tabItem {
                        Label("Proxy", systemImage: "network")
                    }
                    .tag(2)

                SettingsScreen(bridge: bridge, bgKeeper: bgKeeper, isSleepOLED: $isSleepOLED, onToast: flashToast)
                    .tabItem {
                        Label("Cài đặt", systemImage: "gearshape.fill")
                    }
                    .tag(3)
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
                                .foregroundColor(.white)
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

            if let msg = toastMsg {
                VStack {
                    Text(msg)
                        .font(.caption.bold())
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                        .padding(.top, 52)
                        .padding(.horizontal, 16)
                    Spacer()
                }
            }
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
