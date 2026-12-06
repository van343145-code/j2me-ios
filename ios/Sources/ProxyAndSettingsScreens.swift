import SwiftUI

// MARK: - Tab 3: Authentic ZModForm Proxy Manager (SOCKS5 / HTTP CONNECT + Live Ping)

struct ProxyScreen: View {
    @ObservedObject var bridge: CoreBridge
    var onToast: (String) -> Void

    @State private var showAddProxy = false
    @State private var testingId: UInt32? = nil

    @State private var pName = ""
    @State private var pKind = 1 // 1=SOCKS5, 2=HTTP
    @State private var pHost = ""
    @State private var pPort = "1080"
    @State private var pUser = ""
    @State private var pPass = ""

    var body: some View {
        let proxies = bridge.hostState?.proxies ?? []

        VStack(spacing: 6) {
            HStack {
                NsoOutlinedLabel(text: "Danh sách Proxy (\(proxies.count))", size: 12, color: NsoPalette.goldTitle)
                Spacer()
                NsoCloudButton(title: "+ Thêm Proxy", selected: true, fontSize: 11, height: 25) {
                    showAddProxy = true
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            if proxies.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    NsoOutlinedLabel(text: "Chưa cấu hình Proxy nào", size: 12.5, color: NsoPalette.yellowInput)
                    Text("Gắn Proxy SOCKS5 hoặc HTTP CONNECT riêng cho từng nick để tách IP khi treo nhiều tài khoản.")
                        .font(.system(size: 11))
                        .foregroundColor(NsoPalette.creamText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    NsoCloudButton(title: "+ Thêm Proxy SOCKS5 / HTTP", selected: true, fontSize: 11.5, height: 28) {
                        showAddProxy = true
                    }
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(proxies) { p in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    NsoOutlinedLabel(text: p.name.isEmpty ? "\(p.host):\(p.port)" : p.name, size: 12.5, color: NsoPalette.yellowInput)
                                    Text(p.kind_str)
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(NsoPalette.sectionFill)
                                        .foregroundColor(.cyan)
                                        .overlay(Rectangle().stroke(Color.cyan.opacity(0.6), lineWidth: 0.8))
                                    Spacer()
                                    NsoOutlinedLabel(
                                        text: p.status,
                                        size: 10,
                                        color: p.ping >= 0 ? NsoPalette.onlineGreen : NsoPalette.mutedCream,
                                        monospaced: true
                                    )
                                }
                                Text("\(p.host):\(p.port)\(p.user.isEmpty ? "" : " · user: \(p.user)")")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(NsoPalette.creamText)

                                HStack(spacing: 6) {
                                    NsoCloudButton(
                                        title: testingId == p.id ? "Đang test..." : "Test Ping",
                                        selected: false,
                                        fontSize: 10.5,
                                        height: 24
                                    ) {
                                        guard testingId != p.id else { return }
                                        testingId = p.id
                                        bridge.testProxyAsync(p.id) { res in
                                            testingId = nil
                                            onToast("Proxy \(p.host): \(res)")
                                        }
                                    }
                                    Spacer()
                                    NsoCloudButton(
                                        title: "Xóa",
                                        selected: false,
                                        textColor: Color(red: 1.0, green: 0.45, blue: 0.40),
                                        fontSize: 10.5,
                                        height: 24
                                    ) {
                                        bridge.deleteProxy(p.id)
                                        onToast("Đã xóa Proxy \(p.host)")
                                    }
                                }
                            }
                            .padding(8)
                            .background(NsoPalette.rowFill)
                            .overlay(Rectangle().stroke(NsoPalette.rowBorder, lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
                }
            }
        }
        .sheet(isPresented: $showAddProxy) {
            ZStack {
                NsoScenicBackdrop(bgId: 0, scrollSpeed: 8.0, dimOpacity: 0.25)
                NsoWoodPanel(titleBadge: "Thêm Proxy Mới", contentPadding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        NsoRecessedInput(placeholder: "Tên gợi nhớ (VD: Proxy VNPT 1)", text: $pName)
                        HStack(spacing: 6) {
                            NsoCloudButton(title: "SOCKS5", selected: pKind == 1, fontSize: 11, height: 26, expand: true) { pKind = 1 }
                            NsoCloudButton(title: "HTTP CONNECT", selected: pKind == 2, fontSize: 11, height: 26, expand: true) { pKind = 2 }
                        }
                        NsoRecessedInput(placeholder: "IP / Domain Proxy", text: $pHost)
                        NsoRecessedInput(placeholder: "Port (1080 / 8080)", text: $pPort, keyboard: .numberPad)
                        NsoRecessedInput(placeholder: "Username (nếu có)", text: $pUser)
                        NsoRecessedSecureInput(placeholder: "Password (nếu có)", text: $pPass)

                        HStack(spacing: 8) {
                            NsoCloudButton(title: "Lưu Proxy", selected: true, fontSize: 12, height: 30, expand: true) {
                                let h = pHost.trimmingCharacters(in: .whitespaces)
                                guard !h.isEmpty else { return }
                                let port = UInt16(pPort) ?? 1080
                                bridge.addProxy(
                                    name: pName.isEmpty ? "\(h):\(port)" : pName,
                                    kind: UInt8(pKind), host: h, port: port, user: pUser, pass: pPass
                                )
                                pName = ""; pHost = ""; pUser = ""; pPass = ""
                                onToast("Đã thêm Proxy \(h):\(port)")
                                showAddProxy = false
                            }
                            NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 30, expand: true) {
                                showAddProxy = false
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(12)
            }
            .preferredColorScheme(.dark)
        }
    }
}

// MARK: - Tab 4: Authentic ZModForm Servers, Background Keep-Alive & Socket Logs

struct SettingsScreen: View {
    @ObservedObject var bridge: CoreBridge
    @ObservedObject var bgKeeper: BackgroundKeeper
    @Binding var isSleepOLED: Bool
    var onToast: (String) -> Void

    @State private var showAddServer = false
    @State private var sName = ""
    @State private var sHost = ""
    @State private var sPort = "14444"
    @State private var sType = "0"

    var body: some View {
        let state = bridge.hostState
        let servers = state?.servers ?? []
        let logs = state?.logs ?? []

        ScrollView {
            VStack(spacing: 5) {
                NsoSectionHeader(title: "Treo nền iOS & Tiết kiệm Pin")
                NsoEntryRow {
                    NsoAmberSwitch(isOn: Binding(
                        get: { bgKeeper.isActive },
                        set: { on in
                            bgKeeper.setEnabled(on)
                            onToast(on ? "Đã BẬT giữ kết nối nền" : "Đã TẮT giữ nền")
                        }
                    ))
                    NsoOutlinedLabel(text: "Giữ mạng khi khóa máy (Silent Audio)", size: 11.5, color: .white)
                    Spacer()
                }
                NsoEntryRow {
                    NsoOutlinedLabel(text: "Tắt sáng màn hình OLED (0 FPS GPU)", size: 11.5, color: .white)
                    Spacer()
                    NsoCloudButton(title: "Bật Tối OLED", selected: true, fontSize: 10.5, height: 24) {
                        isSleepOLED = true
                        bridge.setOledLowPower(true)
                    }
                }

                NsoSectionHeader(title: "Danh sách Máy chủ NSO (\(servers.count))")
                ForEach(servers) { sv in
                    NsoEntryRow {
                        VStack(alignment: .leading, spacing: 2) {
                            NsoOutlinedLabel(text: sv.name, size: 12, color: NsoPalette.yellowInput)
                            Text("\(sv.host):\(sv.port)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(NsoPalette.creamText)
                        }
                        Spacer()
                        if !sv.builtin {
                            NsoCloudButton(
                                title: "Xóa",
                                selected: false,
                                textColor: Color(red: 1.0, green: 0.45, blue: 0.40),
                                fontSize: 10,
                                height: 22
                            ) {
                                bridge.deleteServer(sv.id)
                                onToast("Đã xóa server \(sv.name)")
                            }
                        } else {
                            Text("Gốc")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(NsoPalette.mutedCream)
                        }
                    }
                }
                NsoCloudButton(title: "+ Thêm Server Riêng (IP:Port)", selected: false, fontSize: 11, height: 26, expand: true) {
                    showAddServer = true
                }

                NsoSectionHeader(title: "Nhật ký Socket (\(logs.count))")
                VStack(alignment: .leading, spacing: 3) {
                    if logs.isEmpty {
                        Text("Chưa có nhật ký kết nối.")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(NsoPalette.mutedCream)
                    } else {
                        ForEach(Array(logs.reversed().prefix(20).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(NsoPalette.onlineGreen)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NsoPalette.inputWell)
                .overlay(Rectangle().stroke(NsoPalette.sectionBorder, lineWidth: 1))

                NsoSectionHeader(title: "Thông tin bản dựng")
                NsoEntryRow {
                    NsoOutlinedLabel(text: "NSOVTIDOL QLTK v3.0.0 (Build 13)", size: 11, color: NsoPalette.goldTitle)
                    Spacer()
                    Text("100% Rust iOS Renderer + 15 Auto + CMD + ReLogin")
                        .font(.system(size: 10))
                        .foregroundColor(NsoPalette.creamText)
                }
            }
            .padding(6)
        }
        .sheet(isPresented: $showAddServer) {
            ZStack {
                NsoScenicBackdrop(bgId: 0, scrollSpeed: 8.0, dimOpacity: 0.25)
                NsoWoodPanel(titleBadge: "Thêm Máy Chủ NSO", contentPadding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        NsoRecessedInput(placeholder: "Tên máy chủ (VD: NSO Test)", text: $sName)
                        NsoRecessedInput(placeholder: "IP hoặc Domain", text: $sHost)
                        NsoRecessedInput(placeholder: "Port (mặc định 14444)", text: $sPort, keyboard: .numberPad)
                        NsoRecessedInput(placeholder: "Server Type (mặc định 0)", text: $sType, keyboard: .numberPad)

                        HStack(spacing: 8) {
                            NsoCloudButton(title: "Lưu Máy Chủ", selected: true, fontSize: 12, height: 30, expand: true) {
                                let h = sHost.trimmingCharacters(in: .whitespaces)
                                guard !h.isEmpty else { return }
                                let port = UInt16(sPort) ?? 14444
                                let st = UInt8(sType) ?? 0
                                bridge.addServer(name: sName.isEmpty ? h : sName, host: h, port: port, serverType: st)
                                sName = ""; sHost = ""; sPort = "14444"; sType = "0"
                                onToast("Đã thêm máy chủ \(h):\(port)")
                                showAddServer = false
                            }
                            NsoCloudButton(title: "Đóng", selected: false, fontSize: 12, height: 30, expand: true) {
                                showAddServer = false
                            }
                        }
                    }
                }
                .padding(12)
            }
            .preferredColorScheme(.dark)
        }
    }
}
